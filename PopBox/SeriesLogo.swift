import SwiftUI
import SwiftData
import Vision
import PhotosUI
import AVFoundation

@Model final class SavedSeriesLogo {
    var series: String
    @Attribute(.externalStorage) var imageData: Data

    init(series: String, imageData: Data) {
        self.series = series
        self.imageData = imageData
    }
}

enum SeriesLogo {
    static let suggested = CGRect(x: 0.25, y: 0.03, width: 0.52, height: 0.22)

    static func crop(_ data: Data, rect: CGRect = suggested) -> Data? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let pixels = CGRect(x: rect.minX * CGFloat(image.width), y: rect.minY * CGFloat(image.height),
                            width: rect.width * CGFloat(image.width), height: rect.height * CGFloat(image.height)).integral
        guard let cropped = image.cropping(to: pixels) else { return nil }
        return UIImage(cgImage: cropped).jpegData(compressionQuality: 0.95)
    }

    static func sagaKey(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "½", with: "1/2")
            .filter { $0.isLetter || $0.isNumber }
    }

    static func sagaIdentity(_ value: String) -> String {
        sagaKey(PackageRecognition.recognizeSagaLogo([value]) ?? value)
    }

    static func recognizedNames(in samples: Set<Data>) async -> [Data: String] {
        await Task.detached {
            var names: [Data: String] = [:]
            for sample in samples {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                guard (try? VNImageRequestHandler(data: sample).perform([request])) != nil else { continue }
                let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                names[sample] = PackageRecognition.recognizeSagaLogo(lines)
            }
            return names
        }.value
    }

    static func feature(_ data: Data) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        request.imageCropAndScaleOption = .scaleFit
        try VNImageRequestHandler(data: data).perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }
}

struct LogoCropEditor: View {
    let data: Data
    var isSticker = false
    var isFrontPhoto = false
    let onSave: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var x = SeriesLogo.suggested.minX
    @State private var y = SeriesLogo.suggested.minY
    @State private var width = SeriesLogo.suggested.width
    @State private var height = SeriesLogo.suggested.height
    @State private var preview: UIImage?
    @State private var error: String?
    init(data: Data, isSticker: Bool = false, isFrontPhoto: Bool = false,
         initialCrop: CGRect? = nil, onSave: @escaping (Data) -> Void) {
        self.data = data
        self.isSticker = isSticker
        self.isFrontPhoto = isFrontPhoto
        self.onSave = onSave
        let fullImage = CGRect(x: 0, y: 0, width: 1, height: 1)
        let proposed = (initialCrop ?? (isFrontPhoto ? fullImage : SeriesLogo.suggested)).intersection(fullImage)
        let initial = proposed.isNull || proposed.width < 0.01 || proposed.height < 0.01 ? fullImage : proposed
        _x = State(initialValue: initial.minX)
        _y = State(initialValue: initial.minY)
        _width = State(initialValue: initial.width)
        _height = State(initialValue: initial.height)
    }

    private var rect: CGRect {
        CGRect(x: min(x, 1-width), y: min(y, 1-height), width: width, height: height)
    }
    private var guideBinding: Binding<CGRect?> {
        Binding(
            get: { rect },
            set: { updated in
                guard let updated else { return }
                x = updated.minX
                y = updated.minY
                width = updated.width
                height = updated.height
            }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .overlay {
                                GeometryReader { geometry in
                                    CameraGuide(viewport: geometry.size, normalizedGuide: guideBinding,
                                                initialGuide: SeriesLogo.suggested, minimumSide: 24)
                                }
                            }
                    }
                    Text(isFrontPhoto ? "Fit the frame around the front of the package." : (isSticker ? "Fit the frame around a single sticker." : "Fit the frame around the series logo.")).font(.subheadline)
                    VStack(alignment: .leading) {
                        Text("Horizontal")
                        Slider(value: $x, in: 0...max(0.001, 1 - width))
                            .disabled(width == 1)
                            .accessibilityLabel("Horizontal")
                        Text("Vertical")
                        Slider(value: $y, in: 0...max(0.001, 1 - height))
                            .disabled(height == 1)
                            .accessibilityLabel("Vertical")
                        Text("Width")
                        Slider(value: Binding(get: { width }, set: {
                            width = $0
                            x = min(x, 1 - width)
                        }), in: 0.01...1)
                        .accessibilityLabel("Width")
                        Text("Height")
                        Slider(value: Binding(get: { height }, set: {
                            height = $0
                            y = min(y, 1 - height)
                        }), in: 0.01...1)
                        .accessibilityLabel("Height")
                    }
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit().frame(maxHeight: 100)
                    }
                    Button(isSticker || isFrontPhoto ? "Use Crop" : "Save Logo") {
                        guard let cropped = SeriesLogo.crop(data, rect: rect) else {
                            error = "Couldn't crop this image."
                            return
                        }
                        onSave(cropped)
                        dismiss()
                    }.buttonStyle(PopButtonStyle())
                    if let error { Text(error).foregroundStyle(.red) }
                }.padding()
            }.popScreen().navigationTitle(isFrontPhoto ? "Crop Photo" : (isSticker ? "Crop Sticker" : "Crop Logo"))
                .toolbar { Button("Cancel") { dismiss() } }
                .task(id: rect) {
                    let selection = rect
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    preview = SeriesLogo.crop(data, rect: selection).flatMap { UIImage(data: $0) }
                }
        }
    }
}

private enum LogoGroupID: Hashable, Sendable {
    case saga(String)
    case image(Data)
}

private struct LogoGroup: Identifiable {
    let id: LogoGroupID
    let figures: [Figure]
    let samples: [Data]
    let savedLogos: [SavedSeriesLogo]
    let title: String

    static func make(from figures: [Figure], names: [Data: String], saved: [SavedSeriesLogo]) -> [Self] {
        let sorted = figures.filter { $0.modelContext != nil && !$0.isDeleted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        func knownSaga(_ figure: Figure) -> String? {
            PackageRecognition.recognizeSagaLogo([figure.saga]) ?? figure.seriesLogoData.flatMap { names[$0] }
        }
        // Exact copies use a common entry even if one record has no saga or a typo.
        var titleByImage = names
        for figure in sorted {
            guard let data = figure.seriesLogoData else { continue }
            if let title = knownSaga(figure) {
                titleByImage[data] = title
            } else if titleByImage[data] == nil, !SeriesLogo.sagaKey(figure.saga).isEmpty {
                titleByImage[data] = figure.saga
            }
        }
        var titles: [LogoGroupID: String] = [:]
        var grouped: [LogoGroupID: [Figure]] = [:]
        for figure in sorted {
            let title = knownSaga(figure) ?? figure.seriesLogoData.flatMap { titleByImage[$0] } ?? figure.saga
            let key = SeriesLogo.sagaIdentity(title)
            let id: LogoGroupID
            if !key.isEmpty { id = .saga(key) }
            else if let data = figure.seriesLogoData { id = .image(data) }
            else { continue }
            titles[id] = key.isEmpty ? figure.name : title
            grouped[id, default: []].append(figure)
        }
        let additions = Dictionary(grouping: saved.filter { !$0.isDeleted }) {
            LogoGroupID.saga(SeriesLogo.sagaIdentity($0.series))
        }
        return Set(grouped.keys).union(additions.keys).compactMap { id -> Self? in
            let items = grouped[id] ?? []
            let savedLogos = additions[id] ?? []
            var seen: Set<Data> = []
            let samples = (savedLogos.map(\.imageData) + uniqueSamples(items)).filter { seen.insert($0).inserted }
            guard !samples.isEmpty else { return nil }
            return Self(id: id, figures: items, samples: samples, savedLogos: savedLogos,
                        title: savedLogos.first?.series ?? titles[id] ?? "No Series")
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func samples(in figures: [Figure]) -> Set<Data> {
        Set(figures.filter { $0.modelContext != nil && !$0.isDeleted }.compactMap(\.seriesLogoData))
    }

    private static func uniqueSamples(_ figures: [Figure]) -> [Data] {
        var seen: Set<Data> = []
        return figures.compactMap(\.seriesLogoData).filter { seen.insert($0).inserted }
    }
}

private struct LogoGroupLink: View {
    let group: LogoGroup
    let names: [Data: String]

    var body: some View {
        NavigationLink {
            LogoGroupFigures(id: group.id, title: group.title, names: names)
        } label: {
            LogoGroupLabel(group: group)
        }
    }
}

private struct LogoGroupLabel: View {
    let group: LogoGroup

    var body: some View {
        HStack {
            if let data = group.samples.first, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 90, height: 60)
            }
            VStack(alignment: .leading) {
                Text(group.title)
                Text(group.figures.count == 1 ? "1 figure" : "\(group.figures.count) figures")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct LogoGroupFigures: View {
    let id: LogoGroupID
    let title: String
    let names: [Data: String]
    @Query(sort: \SavedSeriesLogo.series) private var savedLogos: [SavedSeriesLogo]
    @Query private var figures: [Figure]

    var body: some View {
        let group = LogoGroup.make(from: figures, names: names, saved: savedLogos).first { $0.id == id }
        let items = group?.figures.map(FigureListItem.init) ?? []
        List(items) { $0.listLink }
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("No Figures for This Logo", systemImage: "shippingbox")
                }
            }
            .popScreen()
            .navigationTitle(title)
    }
}

struct LogoLibrary: View {
    var managing = false
    @Environment(\.modelContext) private var context
    @State private var addingLogo = false
    @State private var selecting = false
    @State private var selectedIDs: Set<LogoGroupID> = []
    @State private var confirmingDelete = false
    @Query(sort: \SavedSeriesLogo.series) private var savedLogos: [SavedSeriesLogo]
    @Query private var figures: [Figure]
    @State private var query = ""
    @State private var names: [Data: String] = [:]
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var source: Data?
    @State private var cropped: Data?
    @State private var cropping = false
    @State private var showingCamera = false
    @State private var showResults = false
    @State private var error: String?
    private var groups: [LogoGroup] {
        LogoGroup.make(from: figures, names: names, saved: savedLogos)
    }

    var body: some View {
        List {
            Section("Search with an Image") {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label("Choose from Photos", systemImage: "photo")
                }
                Button("Take Photo", systemImage: "camera") {
                    Task { await openCamera() }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Section("Collection Logos") {
                let visibleGroups = groups.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
                if !query.isEmpty { Text("\(visibleGroups.count) matches").font(.caption) }
                if selecting { Text("\(selectedIDs.count) selected").font(.caption) }
                ForEach(visibleGroups) { group in
                    if selecting {
                        let selected = selectedIDs.contains(group.id)
                        Button {
                            if selected { selectedIDs.remove(group.id) } else { selectedIDs.insert(group.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(PopTheme.mint).accessibilityHidden(true)
                                LogoGroupLabel(group: group)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    } else {
                        LogoGroupLink(group: group, names: names)
                            .deleteSwipe(enabled: managing) {
                                selectedIDs = [group.id]
                                confirmingDelete = true
                            }
                    }
                }
                if groups.isEmpty && query.isEmpty {
                    Text("Save a logo from a figure's front photo.")
                }
            }
        }.popScreen().navigationTitle(managing ? "Logos" : "Search by Logo")
            .toolbar {
                if managing {
                    if selecting {
                        Button("Cancel", action: endSelection)
                        Button("Delete Selected", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                            .disabled(selectedIDs.isEmpty)
                    } else {
                        Button("Select", systemImage: "checkmark.circle") { selecting = true }
                            .disabled(groups.isEmpty)
                        Button("Add Logo", systemImage: "plus") { addingLogo = true }
                    }
                }
            }
            .sheet(isPresented: $addingLogo) { AddSeriesLogoView() }
            .confirmationDialog("Delete \(selectedIDs.count) Logos?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: deleteSelectedLogos)
                Button("Cancel", role: .cancel) { if !selecting { endSelection() } }
            } message: {
                Text("Your figures will stay in the collection.")
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Logo Names")
            .task(id: LogoGroup.samples(in: figures)) {
                let recognized = await SeriesLogo.recognizedNames(in: LogoGroup.samples(in: figures))
                if !Task.isCancelled { names = recognized }
            }
            .onChange(of: selectedPhoto) { _, item in
                Task {
                    cropped = nil
                    error = nil
                    do {
                        guard let data = try await item?.loadTransferable(type: Data.self),
                              let image = UIImage(data: data) else { return }
                        let format = UIGraphicsImageRendererFormat()
                        format.scale = 1
                        let scale = min(1, 2400 / max(image.size.width, image.size.height))
                        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        source = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                            image.draw(in: CGRect(origin: .zero, size: size))
                        }.jpegData(compressionQuality: 0.95)
                        cropping = source != nil
                    } catch { self.error = "Couldn't open the image." }
                }
            }
            .sheet(isPresented: $cropping, onDismiss: { if cropped != nil { showResults = true } }) {
                if let source {
                    LogoCropEditor(data: source) { cropped = $0 }
                }
            }
            .sheet(isPresented: $showingCamera, onDismiss: { if cropped != nil { showResults = true } }) {
                FramedPhotoCapture(title: "Photograph a Logo", aspectRatio: 1.35, minimumSide: 24) { image in
                    cropped = image
                }
            }
            .navigationDestination(isPresented: $showResults) {
                if let cropped { LogoMatches(reference: cropped) }
            }
    }

    private func endSelection() {
        selectedIDs.removeAll()
        selecting = false
    }

    private func deleteSelectedLogos() {
        let targets = groups.filter { selectedIDs.contains($0.id) }
        for group in targets {
            for logo in group.savedLogos where !logo.isDeleted { context.delete(logo) }
            for figure in group.figures where !figure.isDeleted { figure.seriesLogoData = nil }
        }
        do {
            try context.save()
            endSelection()
            error = nil
        } catch {
            context.rollback()
            self.error = "Couldn't delete the logo. " + error.localizedDescription
        }
    }

    @MainActor private func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = "The camera is unavailable. You can choose an image from Photos."
            return
        }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed = permission == .notDetermined
            ? await AVCaptureDevice.requestAccess(for: .video)
            : permission == .authorized
        guard allowed else {
            error = "Allow camera access in Settings to photograph a logo."
            return
        }
        cropped = nil
        error = nil
        showingCamera = true
    }
}

struct LogoMatches: View {
    let reference: Data
    var onSelect: ((Data, String?) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedSeriesLogo.series) private var savedLogos: [SavedSeriesLogo]
    @Query private var figures: [Figure]
    @State private var query = ""
    @State private var names: [Data: String] = [:]
    @State private var rankedIDs: [LogoGroupID] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        List {
            if let image = UIImage(data: reference) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 100)
            }
            Text(onSelect == nil ? "Series ranked by visual similarity." : "Choose an existing logo to use for this figure.")
                .font(.caption)
            if loading { ProgressView("Comparing Logos…") }
            if failed && onSelect == nil { Text("Couldn't compare the images. Try again.") }
            let groups = LogoGroup.make(from: figures, names: names, saved: savedLogos)
                .filter { query.isEmpty || $0.title.localizedStandardContains(query) }
            if !query.isEmpty {
                let count = onSelect == nil ? groups.filter { rankedIDs.contains($0.id) }.count : groups.count
                Text("\(count) matches").font(.caption)
            } else if !loading && !failed {
                Text("\(rankedIDs.count) results").font(.caption)
            }
            if let onSelect {
                let ranked = rankedIDs.compactMap { id in groups.first { $0.id == id } }
                let rankedSet = Set(rankedIDs)
                let remaining = groups.filter { !rankedSet.contains($0.id) }
                if !ranked.isEmpty {
                    Section("Similar Logos") {
                        ForEach(ranked) { group in selectButton(group, onSelect: onSelect) }
                    }
                }
                if !remaining.isEmpty {
                    Section(ranked.isEmpty ? "Collection Logos" : "Other Collection Logos") {
                        ForEach(remaining) { group in selectButton(group, onSelect: onSelect) }
                    }
                }
                if groups.isEmpty { Text("No saved logos yet.") }
            } else {
                ForEach(rankedIDs, id: \.self) { id in
                    if let group = groups.first(where: { $0.id == id }) {
                        LogoGroupLink(group: group, names: names)
                    }
                }
                if !loading && !failed && rankedIDs.isEmpty { Text("No logos to compare yet.") }
            }
        }.popScreen().navigationTitle("Logo Search Results")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Logo Names")
            .task(id: LogoGroup.samples(in: figures)) {
                let recognized = await SeriesLogo.recognizedNames(in: LogoGroup.samples(in: figures))
                guard !Task.isCancelled else { return }
                names = recognized
                let candidates = LogoGroup.make(from: figures, names: names, saved: savedLogos).map { ($0.id, $0.samples) }
                let referenceData = reference
                let scores = await Task.detached { () -> [(LogoGroupID, Float)]? in
                    guard !candidates.isEmpty else { return [] }
                    guard let target = try? SeriesLogo.feature(referenceData) else { return nil }
                    return candidates.compactMap { id, samples in
                        let distances = samples.compactMap { data -> Float? in
                            guard let feature = try? SeriesLogo.feature(data) else { return nil }
                            var distance: Float = 0
                            guard (try? target.computeDistance(&distance, to: feature)) != nil else { return nil }
                            return distance
                        }
                        guard let best = distances.min() else { return nil }
                        return (id, best)
                    }.sorted { $0.1 < $1.1 }
                }.value
                guard !Task.isCancelled else { return }
                failed = scores == nil || (scores?.isEmpty == true && !candidates.isEmpty)
                rankedIDs = (scores ?? []).prefix(20).map(\.0)
                loading = false
            }
    }

    private func selectButton(_ group: LogoGroup, onSelect: @escaping (Data, String?) -> Void) -> some View {
        Button {
            guard let logo = group.samples.first else { return }
            let series: String?
            if case .saga = group.id { series = group.title } else { series = nil }
            onSelect(logo, series)
            dismiss()
        } label: {
            LogoGroupLabel(group: group)
        }
    }
}
