import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

struct StickerImageSearch: View {
    @Query private var figures: [Figure]
    @Query private var samples: [StickerSample]
    @State private var picker: PhotosPickerItem?
    @State private var source: Data?
    @State private var reference: Data?
    @State private var cropping = false
    @State private var camera = false
    @State private var loading = false
    @State private var matchedTags: Set<String> = []
    @State private var selectedTags: Set<String> = []
    @State private var query = ""

    private var availableTags: [String] {
        let tags = PackageRecognition.stickerLabels + StickerReference.all.map(\.title) +
            samples.filter { !$0.isDeleted }.map(\.name) + figures.filter { !$0.isDeleted }.flatMap(\.tags)
        var seen: Set<String> = []
        return tags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .filter { seen.insert($0.lowercased()).inserted && (query.isEmpty || $0.localizedStandardContains(query)) }
    }
    @State private var error: String?

    private var matches: [Figure] {
        let tags = selectedTags.isEmpty ? matchedTags : selectedTags
        return figures.filter {
            !$0.isDeleted && !Set($0.tags.map { $0.lowercased() }).isDisjoint(with: tags)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section("Search with a Sticker Image") {
                PhotosPicker(selection: $picker, matching: .images) {
                    Label("Choose from Photos", systemImage: "photo")
                }
                Button("Take Photo", systemImage: "camera") { Task { await openCamera() } }
            }
            if let error { Text(error).foregroundStyle(.red) }
            if loading {
                ProgressView("Comparing Stickers…")
            }
            if !selectedTags.isEmpty || (reference != nil && !loading) {
                Section("\(matches.count) matches") {
                    if matches.isEmpty { Text("No figures with matching stickers.").foregroundStyle(.secondary) }
                    ForEach(matches.map(FigureListItem.init)) { $0.listLink }
                }
            }
            Section("Choose Stickers by Name") {
                if !query.isEmpty { Text("\(availableTags.count) sticker names").font(.caption) }
                if !selectedTags.isEmpty {
                    Button("Clear Selection") { selectedTags.removeAll() }
                }
                ForEach(availableTags, id: \.self) { name in
                    let key = name.lowercased()
                    let selected = selectedTags.contains(key)
                    Button {
                        if selected { selectedTags.remove(key) } else { selectedTags.insert(key) }
                    } label: {
                        Label(name, systemImage: selected ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .popScreen()
        .navigationTitle("Search by Sticker")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Sticker Names")
        .task(id: picker) {
            guard let picker else { return }
            do {
                guard let data = try await picker.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                guard !Task.isCancelled else { return }
                let scale = min(1, 1800 / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                source = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }.jpegData(compressionQuality: 0.9)
                error = nil
                cropping = source != nil
            } catch {
                if !Task.isCancelled { self.error = "Couldn't open this photo." }
            }
        }
        .sheet(isPresented: $cropping) {
            if let source { LogoCropEditor(data: source, isSticker: true) { reference = $0 } }
        }
        .sheet(isPresented: $camera) {
            FramedPhotoCapture(title: "Photograph a Sticker", aspectRatio: 1, minimumSide: 24) { reference = $0 }
        }
        .task(id: reference) {
            guard let reference else { return }
            loading = true
            matchedTags = []
            selectedTags = []
            let custom = samples.filter { !$0.isDeleted }.map { ($0.name, $0.imageData) }
            let builtIn = StickerReference.all.compactMap { item in
                UIImage(named: item.id)?.pngData().map { (item.title, $0) }
            }
            let tags = await Task.detached {
                Self.matchingTags(for: reference, references: builtIn + custom)
            }.value
            guard !Task.isCancelled else { return }
            matchedTags = tags
            loading = false
        }
    }

    @MainActor private func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = "Camera unavailable. Choose a sticker image from Photos."
            return
        }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed = permission == .notDetermined
            ? await AVCaptureDevice.requestAccess(for: .video)
            : permission == .authorized
        if allowed {
            error = nil
            camera = true
        } else {
            error = "Allow camera access in Settings to photograph a sticker."
        }
    }

    nonisolated private static func matchingTags(for data: Data, references: [(String, Data)]) -> Set<String> {
        guard let image = UIImage(data: data)?.cgImage,
              let target = try? VisualStickerRecognition.featurePrint(image) else { return [] }
        return Set(references.compactMap { name, data in
            guard let image = UIImage(data: data)?.cgImage,
                  let sample = try? VisualStickerRecognition.featurePrint(image) else { return nil }
            var distance: Float = 0
            guard (try? target.computeDistance(&distance, to: sample)) != nil, distance < 0.35 else { return nil }
            return name.lowercased()
        })
    }
}
