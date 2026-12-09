import SwiftUI

struct SavedStickerScan: Identifiable {
    let id = UUID()
    let imageData: Data
    var isCrop = false
}

struct SavedStickerReview: View {
    let scan: SavedStickerScan
    let references: [StickerSampleReference]
    let onApply: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = PhotoCapture()
    @State private var suggestions: [StickerCandidate] = []
    @State private var selected: Set<String> = []
    @State private var loading = true
    @State private var failed = false

    private var stickerNames: [String] {
        Set(PackageRecognition.stickerLabels + StickerReference.all.map(\.title) + references.map(\.name))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                if let image = UIImage(data: scan.imageData) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                }
                if loading {
                    ProgressView("Detecting Stickers…")
                } else {
                    Section("Review Suggestions") {
                        if failed {
                            Text("Couldn't analyze this photo. You can choose a sticker by name.").foregroundStyle(.secondary)
                        } else if suggestions.isEmpty {
                            Text("No stickers detected. You can choose a sticker by name.").foregroundStyle(.secondary)
                        }
                        ForEach(suggestions) { suggestion in
                            Toggle(isOn: selection(for: suggestion.label)) {
                                HStack {
                                    if let image = UIImage(data: suggestion.photo) {
                                        Image(uiImage: image).resizable().scaledToFit()
                                            .frame(width: 54, height: 54).accessibilityHidden(true)
                                    }
                                    Text(suggestion.label)
                                }
                            }
                        }
                    }
                    Section("Choose by Name") {
                        ForEach(stickerNames.filter { name in !suggestions.contains { $0.label == name } }, id: \.self) { name in
                            Toggle(name, isOn: selection(for: name))
                        }
                    }
                }
            }
            .popScreen()
            .navigationTitle("Review Stickers")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply Selected") {
                        onApply(selected.sorted())
                        dismiss()
                    }
                    .disabled(loading || selected.isEmpty)
                }
            }
            .task { await detect() }
        }
    }

    private func selection(for name: String) -> Binding<Bool> {
        Binding(get: { selected.contains(name) }, set: { enabled in
            if enabled { selected.insert(name) } else { selected.remove(name) }
        })
    }

    @MainActor private func detect() async {
        defer { loading = false }
        guard let image = UIImage(data: scan.imageData) else { failed = true; return }
        do {
            let (result, _) = try await camera.process(image, stickerCrop: scan.isCrop, customStickerReferences: references)
            guard !Task.isCancelled else { return }
            var seen: Set<String> = []
            suggestions = result.stickerCandidates.filter {
                $0.label != SignatureRecognition.tag && seen.insert($0.label.lowercased()).inserted
            }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
