import SwiftUI
import SwiftData
import VisionKit
import Vision
import ImageIO
import AVFoundation
import AudioToolbox

struct FigureForm: View {
    var initialBox: StorageBox?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedSeriesLogo.series) private var savedLogos: [SavedSeriesLogo]
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query private var savedFigures: [Figure]
    @Query(sort: \StickerSample.name) private var stickerSamples: [StickerSample]
    @State private var box: StorageBox?
    @State private var draft = PackageRecognition(size: FigureSize.standard)
    @State private var photo: Data?
    @State private var seriesLogo: Data?
    @State private var editingLogo = false
    @State private var stickerToCrop: StickerCandidate?
    @State private var logoWasAdjusted = false
    @State private var logoBeforeSelection: (image: Data?, saga: String)?
    @State private var duplicateMessage = ""
    @State private var confirmingDuplicate = false
    @State private var continueAfterDuplicate = false
    @State private var scanning = false
    @State private var creatingBox = false
    @State private var initialized = false
    @State private var finishing = false
    @State private var completed = false
    @State private var savedCount = 0
    @State private var quantity = 1
    @State private var error: String?
    @State private var stickerText = ""
    @State private var barcodeDetails = ""
    @State private var barcode = ""
    @State private var catalogURL = ""
    @State private var officialImageData: Data?
    @State private var catalog = false
    @State private var lookupBarcodeAfterScan = false
    @State private var startsCatalogWithPhoto = false
    @State private var frontOnly = false
    @State private var variantsOnly = false
    @State private var lookingUp = false
    @State private var reviewedStickerCount = 0
    @State private var confirmedStickerCount = 0
    @State private var stickerSampleCandidate: StickerCandidate?
    @State private var addingStickerSample = false
    @State private var selectingStickerFromPhoto = false
    @FocusState private var stickerEntryFocused: Bool
    private var variants: [String] {
        Array(Set(PackageRecognition.stickerLabels).union(StickerReference.all.map(\.title)).union(draft.stickerCandidates.map(\.label)).union(stickerSamples.map(\.name)).union(savedFigures.flatMap { $0.tags }).union(draft.tags)).sorted()
    }
    private var hasDraft: Bool { photo != nil || !draft.name.isEmpty || !draft.rawText.isEmpty }
    private var canSave: Bool { draft.stickerCandidates.isEmpty && !lookingUp && box != nil && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                if completed {
                    Section {
                        Label("Box Complete", systemImage: "checkmark.circle.fill").font(.title2)
                        Text("Saved \(savedCount) figures in \(box?.name ?? "the box").")
                        Button("Pack Another Box") { box = nil; savedCount = 0; completed = false }.buttonStyle(PopButtonStyle())
                        Button("Done") { dismiss() }
                    }
                } else if let box {
                    Section {
                        Label(box.name, systemImage: "shippingbox.fill").font(.title2.bold())
                        Text("\(savedCount) added this session").foregroundStyle(.secondary)
                    }
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260)
                    }
                    Button(hasDraft ? "Scan Again" : "Scan Next Funko", systemImage: "camera.fill") {
                        frontOnly = false
                        variantsOnly = false
                        Task { await openCamera() }
                    }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
                    if lookingUp {
                        Label("Barcode scanned. Turn the package around to photograph the front.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityAddTraits(.updatesFrequently)
                        ProgressView("Looking up barcode details…")
                    }
                    if hasDraft {
                        if photo != nil || !draft.stickerCandidates.isEmpty || reviewedStickerCount > 0 {
                            Section("Sticker Review") {
                                let detected = reviewedStickerCount + draft.stickerCandidates.count
                                Text(detected == 1 ? "1 sticker detected" : "\(detected) stickers detected")
                                    .font(.headline)
                                    .accessibilityAddTraits(.updatesFrequently)
                                if let candidate = draft.stickerCandidates.first {
                                    Text("Reviewing \(reviewedStickerCount + 1) of \(detected)")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    stickerReviewRow(candidate)
                                        .id(candidate.id)
                                } else if detected > 0 {
                                    Text(confirmedStickerCount == 1
                                         ? "1 sticker confirmed"
                                         : "\(confirmedStickerCount) stickers confirmed")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button("Scan Chase or Glow Sticker Up Close", systemImage: "viewfinder") {
                            variantsOnly = true
                            frontOnly = true
                            Task { await openCamera() }
                        }
                        Button("Add or Update Front Photo") { variantsOnly = false; frontOnly = true; Task { await openCamera() } }
                        Section("Series Logo") {
                            let savedLogo = existingSeriesLogo
                            if let data = logoWasAdjusted ? seriesLogo : (savedLogo ?? seriesLogo),
                               let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 100)
                                if logoBeforeSelection != nil || (!logoWasAdjusted && savedLogo != nil) {
                                    Label("Logo already in your collection", systemImage: "checkmark.circle")
                                        .foregroundStyle(PopTheme.mint)
                                } else {
                                    Label("New logo. It will be added when you save.", systemImage: "plus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                NavigationLink("Search for This Logo") {
                                    LogoMatches(reference: data) { selectedLogo, series in
                                        if logoBeforeSelection == nil {
                                            logoBeforeSelection = (seriesLogo, draft.saga)
                                        }
                                        seriesLogo = selectedLogo
                                        logoWasAdjusted = true
                                        if let series { draft.saga = series }
                                    }
                                }
                            }
                            if logoBeforeSelection != nil || (!logoWasAdjusted && savedLogo != nil) {
                                Button("Use New Logo", systemImage: "arrow.uturn.backward") {
                                    restoreLogoBeforeSelection()
                                    logoWasAdjusted = true
                                }
                            }
                            Button("Adjust Logo Crop") { editingLogo = true }.disabled(photo == nil)
                            Text("Review the suggested crop before saving.").font(.caption)
                        }
                        Section("Catalog") {
                            TextField("Barcode", text: $barcode)
                            Text("Barcode Details")
                            TextEditor(text: $barcodeDetails).frame(minHeight: 130)
                                .accessibilityLabel("Barcode Details")
                            Button("Find Listing on Funko.com") {
                                startsCatalogWithPhoto = false
                                catalog = true
                            }
                            Button("Search by Photo in Funko Official", systemImage: "photo.magnifyingglass") {
                                startsCatalogWithPhoto = true
                                catalog = true
                            }
                            .disabled(photo == nil || (draft.name.isEmpty && draft.number.isEmpty && draft.saga.isEmpty))
                            if let url = URL(string: catalogURL), CatalogFields.isProductPage(url) {
                                Link("View on Funko.com", destination: url)
                            }
                            if let officialImageData, let image = UIImage(data: officialImageData) {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160)
                                    .accessibilityLabel("Official Funko photo")
                            }
                        }
                        Section("Review Figure Details") {
                            TextField("Character", text: $draft.name)
                            TextField("Series", text: $draft.saga)
                            TextField("Number", text: $draft.number)
                            TextField("Year", text: $draft.year).keyboardType(.numberPad)
                            FigureSizePicker(size: $draft.size)
                        }
                        Section("Variants and Stickers") {
                            NavigationLink("Sticker Catalog") { StickerReferenceGallery() }
                            if photo != nil {
                                Button("Mark Another Sticker in the Photo", systemImage: "crop") {
                                    selectingStickerFromPhoto = true
                                    addingStickerSample = true
                                }
                            }
                            ForEach(variants, id: \.self) { tag in
                                Toggle(tag, isOn: Binding(get: { draft.tags.contains(tag) }, set: { selected in
                                    if selected { draft.tags.insert(tag) } else { draft.tags.remove(tag) }
                                }))
                            }
                            TextField("Other Sticker", text: $stickerText).focused($stickerEntryFocused)
                            Button("Add Sticker") {
                                let value = stickerText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !value.isEmpty else { return }
                                if let existing = variants.first(where: { $0.localizedCaseInsensitiveCompare(value) == .orderedSame }) {
                                    draft.tags.insert(existing)
                                    stickerText = ""
                                } else {
                                    addingStickerSample = true
                                }
                            }.disabled(stickerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Section("Sticker Details") {
                            TextEditor(text: $draft.stickerDetails).frame(minHeight: 100)
                            Text("Review the text and logos detected in the photo before saving.").font(.caption)
                        }
                        Text("Check the suggested details and add any stickers the photo missed.").font(.caption).foregroundStyle(.secondary)
                        Section("Quantity") {
                            Stepper("Copies: ×\(quantity)", value: $quantity, in: 1...99)
                            Text("Each copy will be saved as a separate figure in this box.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Button("Save and Scan Next", systemImage: "checkmark.circle.fill") { save(next: true) }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear).disabled(!canSave)
                        Button("Save and Finish Box") { save(next: false) }.buttonStyle(PopButtonStyle(primary: false)).disabled(!canSave)
                    } else {
                        Button("Add Manually") { draft.rawText = "Manual Entry" }
                    }
                    Button("Finish Box") { finish() }
                } else {
                    Section("Which Box Are You Packing?") {
                        ForEach(boxes) { candidate in
                            Button(candidate.name) {
                                box = candidate
                                Task { await openCamera() }
                            }
                        }
                        Button("Create Box", systemImage: "plus") { creatingBox = true }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }
            .popScreen()
            .disabled(lookingUp)
            .navigationTitle(completed ? "Batch Saved" : "Pack Box")
            .toolbar { Button("Close") { if hasDraft { finishing = true } else { dismiss() } }.disabled(lookingUp) }
            .interactiveDismissDisabled(hasDraft || lookingUp)
            .confirmationDialog("You Have an Unsaved Figure", isPresented: $finishing) {
                Button("Save and Finish") { save(next: false) }.disabled(!canSave)
                Button("Discard Figure and Finish", role: .destructive) { resetDraft(); completed = true }
                Button("Keep Editing", role: .cancel) {}
            }
            .alert("You Already Have This Number", isPresented: $confirmingDuplicate) {
                Button(quantity == 1 ? "Save Another Copy" : "Save \(quantity) Copies") { save(next: continueAfterDuplicate, allowDuplicate: true) }
                Button("Review Again", role: .cancel) {}
            } message: { Text(duplicateMessage) }
            .task {
                guard !initialized else { return }
                initialized = true
                box = initialBox
                if box != nil { await openCamera() }
            }
            .sheet(item: $stickerToCrop) { candidate in
                let selection = CGRect(x: candidate.region.minX, y: 1 - candidate.region.maxY,
                                       width: candidate.region.width, height: candidate.region.height)
                LogoCropEditor(data: photo ?? candidate.photo, isSticker: true,
                               initialCrop: photo == nil ? nil : selection) { cropped in
                    guard let index = draft.stickerCandidates.firstIndex(where: { $0.id == candidate.id }) else { return }
                    draft.stickerCandidates[index] = StickerCandidate(label: candidate.label, photo: cropped,
                                                                     region: candidate.region)
                }
            }
            .sheet(isPresented: $editingLogo) {
                if let photo {
                    LogoCropEditor(data: photo) { cropped in
                        restoreLogoBeforeSelection()
                        seriesLogo = cropped
                        logoWasAdjusted = true
                    }
                }
            }
            .sheet(isPresented: $addingStickerSample, onDismiss: {
                stickerSampleCandidate = nil
                selectingStickerFromPhoto = false
            }) {
                StickerSampleCaptureView(initialName: stickerSampleCandidate == nil && !selectingStickerFromPhoto ? stickerText : "",
                                         initialPhoto: stickerSampleCandidate?.photo,
                                         frontPhoto: selectingStickerFromPhoto ? photo : nil) { label in
                    if let candidate = stickerSampleCandidate {
                        resolveSticker(candidate, as: label)
                    } else {
                        draft.tags.insert(label)
                    }
                    stickerText = ""
                }
            }
            .sheet(isPresented: $catalog) {
                FunkoCatalog(query: barcode,
                             fallbackQuery: draft.name, expectedSeries: draft.saga, expectedNumber: draft.number,
                             frontPhoto: photo, existingURL: URL(string: catalogURL),
                             startsWithPhotoSearch: startsCatalogWithPhoto, canImportDetails: true) { fields, image, importDetails in
                    if importDetails {
                        draft.name = fields.name
                        draft.saga = fields.saga
                        draft.number = fields.number
                        if fields.plus { draft.size = "Plus" }
                    }
                    catalogURL = fields.url
                    officialImageData = image
                }
            }
            .sheet(isPresented: $creatingBox) { BoxForm() }
            .sheet(isPresented: $scanning, onDismiss: {
                if lookupBarcodeAfterScan {
                    lookupBarcodeAfterScan = false
                    Task { await lookupBarcode() }

                }
            }) {
                PackageScanner(boxName: box?.name ?? "Box", frontOnly: frontOnly, sealOnly: variantsOnly,
                               customStickerReferences: stickerSamples.map { StickerSampleReference(name: $0.name, matchWord: $0.matchWord, imageData: $0.imageData) }) { result, data, code in
                    if variantsOnly {
                        draft.tags.formUnion(result.tags)
                        draft.stickerDetails = [draft.stickerDetails, result.stickerDetails].filter { !$0.isEmpty }.joined(separator: "\n")
                        let rescanned = Set(result.stickerCandidates.map(\.label))
                        let rescannedEdition = !rescanned.isDisjoint(with: PackageRecognition.editionSealTags)
                        draft.stickerCandidates.removeAll { rescanned.contains($0.label) }
                        draft.stickerCandidates.append(contentsOf: result.stickerCandidates)
                        error = rescannedEdition || !result.tags.isDisjoint(with: PackageRecognition.editionSealTags)
                            ? nil : "No Chase or Glow sticker detected. Move closer, focus, and avoid glare."
                        variantsOnly = false
                        scanning = false
                        return
                    }
                    if let data {
                        photo = data
                        restoreLogoBeforeSelection()
                        logoWasAdjusted = false
                        if !result.name.isEmpty { draft.name = result.name }
                        if !result.saga.isEmpty { draft.saga = result.saga }
                        if !result.number.isEmpty { draft.number = result.number }
                        if result.size != FigureSize.unspecified { draft.size = result.size }
                        draft.rawText = result.rawText
                        draft.tags.formUnion(result.tags)
                        seriesLogo = SeriesLogo.crop(data)
                        draft.stickerDetails = result.stickerDetails
                        reviewedStickerCount = 0
                        confirmedStickerCount = 0
                        draft.stickerCandidates = result.stickerCandidates
                        scanning = false
                        return
                    }
                    barcode = code
                    catalogURL = ""
                    officialImageData = nil
                    seriesLogo = nil
                    logoBeforeSelection = nil
                    logoWasAdjusted = false
                    draft = result
                    photo = data
                    lookupBarcodeAfterScan = true
                    scanning = false
                }
            }
        }
    }

    private func stickerReviewRow(_ candidate: StickerCandidate) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let image = UIImage(data: candidate.photo) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                if candidate.label == SignatureRecognition.tag {
                    Text("Is this Funko signed?").font(.headline)
                    HStack {
                        Button("Yes, Signed") { resolveSticker(candidate, as: SignatureRecognition.tag) }
                        Button("Not Signed") { resolveSticker(candidate, as: nil) }
                    }
                    .buttonStyle(.borderless)
                } else {
                    Text("Is this \(candidate.label)?").font(.headline)
                    HStack {
                        Button("Crop Sticker", systemImage: "crop") { stickerToCrop = candidate }
                        Button("Confirm") { resolveSticker(candidate, as: candidate.label) }
                        Menu("Correct") {
                            Menu("Choose Another Sticker") {
                                ForEach(variants.filter { $0 != candidate.label }, id: \.self) { label in
                                    Button(label) { resolveSticker(candidate, as: label) }
                                }
                            }
                            Button("Add to Catalog", systemImage: "camera") {
                                stickerSampleCandidate = candidate
                                addingStickerSample = true
                            }
                            Button("Not a Sticker", role: .destructive) {
                                resolveSticker(candidate, as: nil)
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func resolveSticker(_ candidate: StickerCandidate, as label: String?) {
        guard draft.stickerCandidates.first?.id == candidate.id else { return }
        if let label {
            draft.tags.insert(label)
            confirmedStickerCount += 1
        } else if candidate.label == SignatureRecognition.tag {
            draft.tags.remove(SignatureRecognition.tag)
        }
        reviewedStickerCount += 1
        draft.stickerCandidates.removeFirst()
    }

    @MainActor private func lookupBarcode() async {
        lookingUp = true

        do {
            if let product = try await BarcodeLookup.shared.lookup(barcode) {
                if draft.saga.isEmpty { draft.saga = PackageRecognition.recognizeSaga([product.title]) ?? "" }
                barcodeDetails = [
                    "Barcode: " + barcode,
                    "Product: " + product.title,
                    product.brand.map { "Brand: " + $0 },
                    product.description,
                    product.category.map { "Category: " + $0 },
                    product.model.map { "Model: " + $0 }
                ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                error = nil
            } else {
                barcodeDetails = "Barcode: " + barcode + "\nNo catalog match."
                error = "No barcode match. Search on Funko.com or enter the details manually."
            }
        } catch {
            barcodeDetails = "Barcode: " + barcode + "\nLookup unavailable. Try again later."
        }
        lookingUp = false
        frontOnly = true
        await openCamera()
    }
    private func resetDraft() { quantity = 1; logoBeforeSelection = nil; logoWasAdjusted = false; seriesLogo = nil; variantsOnly = false; barcodeDetails = ""; frontOnly = false; draft = PackageRecognition(size: FigureSize.standard); reviewedStickerCount = 0; confirmedStickerCount = 0; photo = nil; stickerText = ""; barcode = ""; catalogURL = ""; officialImageData = nil }
    private func finish() { if hasDraft { finishing = true } else { completed = true } }
    private func restoreLogoBeforeSelection() {
        guard let previous = logoBeforeSelection else { return }
        seriesLogo = previous.image
        draft.saga = previous.saga
        logoBeforeSelection = nil
    }

    private var existingSeriesLogo: Data? {
        guard let seriesLogo else { return nil }
        let key = SeriesLogo.sagaIdentity(draft.saga)
        if let saved = savedLogos.first(where: {
            !$0.isDeleted && ($0.imageData == seriesLogo || (!key.isEmpty && SeriesLogo.sagaIdentity($0.series) == key))
        }) { return saved.imageData }
        return savedFigures.lazy.compactMap { figure -> Data? in
            guard figure.modelContext != nil, !figure.isDeleted, let savedLogo = figure.seriesLogoData else { return nil }
            if savedLogo == seriesLogo || (!key.isEmpty && SeriesLogo.sagaIdentity(figure.saga) == key) {
                return savedLogo
            }
            return nil
        }.first
    }

    private var logoToSave: Data? { logoWasAdjusted ? seriesLogo : (existingSeriesLogo ?? seriesLogo) }

    private func save(next: Bool, allowDuplicate: Bool = false) {
        guard canSave else { return }
        let sagaKey = SeriesLogo.sagaIdentity(draft.saga)
        let numberKey = SeriesLogo.sagaKey(draft.number)
        if !allowDuplicate, !numberKey.isEmpty, let existing = savedFigures.first(where: { figure in
            guard SeriesLogo.sagaKey(figure.number) == numberKey else { return false }
            if !sagaKey.isEmpty && SeriesLogo.sagaIdentity(figure.saga) == sagaKey { return true }
            return logoToSave.map { $0 == figure.seriesLogoData } ?? false
        }) {
            let location = existing.box?.name ?? "No Box"
            let stickers = existing.tags.isEmpty ? "" : " · " + existing.tags.joined(separator: ", ")
            duplicateMessage = "\(existing.name) #\(existing.number) · \(location)\(stickers). Continue to save the selected quantity in this box."
            continueAfterDuplicate = next
            confirmingDuplicate = true
            return
        }
        let scanDate: Date? = photo != nil || !barcode.isEmpty ? .now : nil
        let logo = logoToSave
        let copies = (0..<quantity).map { _ in
            let figure = Figure(name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines), saga: draft.saga, number: draft.number, size: draft.size, tags: draft.tags.sorted(), box: box)
            figure.year = draft.year.trimmingCharacters(in: .whitespacesAndNewlines)
            figure.photoData = photo
            figure.lastScannedAt = scanDate
            figure.seriesLogoData = logo
            figure.stickerDetails = draft.stickerDetails
            figure.barcode = barcode
            figure.barcodeDetails = barcodeDetails
            figure.catalogURL = catalogURL.isEmpty ? nil : catalogURL
            figure.officialImageData = officialImageData
            context.insert(figure)
            return figure
        }
        do {
            try context.save()
            savedCount += copies.count
            resetDraft()
            error = nil
            if next { Task { await openCamera() } } else { completed = true }
        } catch {
            for figure in copies { context.delete(figure) }
            self.error = "Couldn't save. Your scan is still here. \(error.localizedDescription)"
        }
    }
    @MainActor private func openCamera() async {
        guard DataScannerViewController.isSupported else {
            error = "This device doesn't support scanning. Use Add Manually."
            return
        }
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted, DataScannerViewController.isAvailable else {
            error = "Allow camera access in Settings to scan."
            return
        }
        error = nil
        scanning = true
    }
}

@MainActor final class PhotoCapture: ObservableObject {
    weak var scanner: DataScannerViewController?
    func process(_ image: UIImage, sealOnly: Bool = false, stickerCrop: Bool = false,
                 customStickerReferences: [StickerSampleReference] = []) async throws -> (PackageRecognition, Data) {
        let maxSide: CGFloat = 3200
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = normalized.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
        let result = try await Task.detached {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(data: data).perform([request])
            let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            // Vision measures y from the bottom. Prefer the large print on the
            // bottom nameplate over the fine print beneath it.
            let nameplate = observations.filter {
                $0.boundingBox.midY < 0.40 && $0.boundingBox.midX > 0.15 && $0.boundingBox.midX < 0.85
            }.sorted {
                let first = $0.boundingBox
                let second = $1.boundingBox
                return first.height * (1 - first.midY) > second.height * (1 - second.midY)
            }
            var result = PackageRecognition.recognize(
                observations.compactMap { $0.topCandidates(1).first?.string },
                nameLines: nameplate.compactMap { $0.topCandidates(1).first?.string }
            )
            result.number = Self.boxNumber(in: observations) ?? ""
            // The whole crop has text and circular artwork unrelated to the edition seal.
            result.tags.subtract(PackageRecognition.editionSealTags)
            result.stickerDetails = StickerRecognition.recognize(
                observations.compactMap { $0.topCandidates(1).first?.string }
            ).details
            let sealRegion = (sealOnly || stickerCrop) ? CGRect(x: 0, y: 0, width: 1, height: 1)
                : CGRect(x: 0.64, y: 0.73, width: 0.36, height: 0.27)
            if let pixels = CGImageSourceCreateWithData(data as CFData, nil),
               let front = CGImageSourceCreateImageAtIndex(pixels, 0, nil) {
                if let number = Self.readNumberCorner(front) {
                    result.number = number
                }
                if !sealOnly && !stickerCrop {
                    let header = CGRect(x: 0.34, y: 0, width: 0.46, height: 0.22)
                    let headerLines = Self.readCrop(front, region: header, includeAlternatives: true)
                    if let saga = PackageRecognition.recognizeSagaLogo(headerLines) {
                        result.saga = saga
                    } else {
                        let headerLines = Self.readCrop(front, region: CGRect(x: 0, y: 0, width: 1, height: 0.26))
                        result.saga = PackageRecognition.recognizeSagaLogo(headerLines) ?? result.saga
                    }
                }
                let sealText = Self.readCrop(front, region: sealRegion, variantsOnly: true)
                result.addPieceCountEvidence(from: sealText)
                result.addVariantEvidence(from: sealText)
                if !result.hasEditionSeal, !result.hasPieceCountSeal,
                   VisualStickerRecognition.detectsChaseBadge(in: front, region: sealRegion) {
                    result.addEditionSeal("Chase", detail: "Chase sticker identified by its design")
                }
            }
            let visual = VisualStickerRecognition.recognize(data: data, text: observations, sealRegion: sealRegion,
                                                             customReferences: customStickerReferences)
            let visualSeals = visual.labels.intersection(PackageRecognition.editionSealTags)
            if let seal = visualSeals.first, visualSeals.count == 1, seal != "Chase" || !result.hasPieceCountSeal {
                result.addEditionSeal(seal, detail: "\(seal) sticker identified by its design")
            }
            result.tags.formUnion(visual.labels.subtracting(PackageRecognition.editionSealTags))
            var candidates = visual.candidates.filter {
                !PackageRecognition.editionSealTags.contains($0.label) || result.tags.contains($0.label)
            }
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let front = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                let seen = Set(candidates.map(\.label))
                for label in result.tags.intersection(PackageRecognition.editionSealTags).subtracting(seen).sorted() {
                    let region = CGRect(x: sealRegion.minX, y: 1 - sealRegion.maxY,
                                        width: sealRegion.width, height: sealRegion.height)
                    if let candidate = VisualStickerRecognition.candidate(label, in: front, region: region) {
                        candidates.append(candidate)
                    }
                }
                var textCandidates: [StickerCandidate] = []
                for observation in observations {
                    guard let text = observation.topCandidates(1).first?.string else { continue }
                    var labels = PackageRecognition.stickerMarkers(in: text.uppercased())
                    labels.formUnion(StickerRecognition.recognize([text]).labels)
                    if labels.count > 1 { labels.remove("Exclusive") }
                    // The full phrase is specific enough to recognize Glow outside the usual seal corner.
                    var edition = PackageRecognition()
                    edition.addVariantEvidence(from: [text])
                    labels.formIntersection(result.tags)
                    if edition.tags.contains("Glow in the Dark") { labels.insert("Glow in the Dark") }
                    for label in labels.sorted() {
                        if let candidate = VisualStickerRecognition.candidate(label, in: front, region: observation.boundingBox) {
                            textCandidates.append(candidate)
                        }
                    }
                }
                candidates.append(contentsOf: textCandidates)
                if !sealOnly && !stickerCrop {
                    let signature = SignatureRecognition.possibleStroke(in: front)
                        ?? observations.lazy.compactMap { observation -> StickerCandidate? in
                            guard let text = observation.topCandidates(1).first?.string,
                                  SignatureRecognition.hasTextEvidence(text) else { return nil }
                            return VisualStickerRecognition.candidate(SignatureRecognition.tag, in: front,
                                                                        region: observation.boundingBox)
                        }.first
                    if let signature { candidates.insert(signature, at: 0) }
                }
            }
            let signature = (sealOnly || stickerCrop) ? nil : candidates.first { $0.label == SignatureRecognition.tag }
            candidates.removeAll { $0.label == SignatureRecognition.tag }
            result.tags.remove(SignatureRecognition.tag)
            if let signature { result.stickerCandidates.append(signature) }
            let localizedLabels = Set(candidates.map(\.label))
            let inferredTags = sealOnly ? result.tags.intersection(PackageRecognition.editionSealTags) : result.tags
            for label in inferredTags.subtracting(localizedLabels).sorted() {
                // OCR can recognize a phrase across multiple lines without finding one sticker rectangle.
                if label == "Exclusive", localizedLabels.contains(where: { name in
                    StickerReference.all.contains { $0.title == name && $0.labels.contains(label) }
                }) { continue }
                candidates.append(StickerCandidate(label: label, photo: data, region: .zero))
            }
            let pendingLabels = Set(candidates.map(\.label))
            result.tags.subtract(pendingLabels)
            if pendingLabels.contains(where: { label in
                StickerReference.all.contains { $0.title == label && $0.labels.contains("Exclusive") }
            }) {
                result.tags.remove("Exclusive")
            }
            for candidate in candidates where !result.stickerCandidates.contains(where: { $0.label != SignatureRecognition.tag && $0.overlaps(candidate) }) {
                result.stickerCandidates.append(candidate)
            }
            let otherVisualDetails = visual.details.split(separator: "\n").filter { line in
                !PackageRecognition.editionSealTags.contains { line.hasPrefix("Visual match: \($0) ") }
            }.joined(separator: "\n")
            let visualDetails = result.hasEditionSeal && visual.labels.isEmpty ? "" : otherVisualDetails
            result.stickerDetails = [result.stickerDetails, visualDetails].filter { !$0.isEmpty }.joined(separator: "\n\n")
            return result
        }.value
        return (result, data)
    }

    nonisolated private static func readNumberCorner(_ image: CGImage) -> String? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let corner = CGRect(x: width * 0.61, y: 0, width: width * 0.39, height: height * 0.29).integral
        guard let crop = image.cropping(to: corner) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: crop).perform([request])) != nil else { return nil }
        return boxNumber(in: request.results ?? [], fromCorner: true)
    }

    nonisolated private static func boxNumber(in observations: [VNRecognizedTextObservation],
                                              fromCorner: Bool = false) -> String? {
        var best: (number: String, score: CGFloat)?
        for observation in observations {
            let region = observation.boundingBox
            guard region.midX >= (fromCorner ? 0.25 : 0.65),
                  region.midY >= (fromCorner ? 0.20 : 0.72),
                  region.height >= (fromCorner ? 0.07 : 0.019) else { continue }
            for candidate in observation.topCandidates(3) where candidate.confidence >= 0.35 {
                guard let number = PackageRecognition.boxNumber(from: candidate.string) else { continue }
                // Prefer the large printed number over small-print numbers in the header.
                let score = region.height * CGFloat(candidate.confidence) * (1 + region.midX)
                if best == nil || score > (best?.score ?? 0) { best = (number, score) }
                break
            }
        }
        return best?.number
    }

    nonisolated private static func readCrop(_ image: CGImage, region: CGRect, orientation: CGImagePropertyOrientation = .up, variantsOnly: Bool = false, includeAlternatives: Bool = false) -> [String] {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let rect = CGRect(x: region.minX * width, y: region.minY * height,
                          width: region.width * width, height: region.height * height).integral
        guard let crop = image.cropping(to: rect) else { return [] }
        let input: CGImage
        if (variantsOnly || includeAlternatives), max(crop.width, crop.height) < 800 {
            let scale = 800.0 / Double(max(crop.width, crop.height))
            let width = Int(Double(crop.width) * scale)
            let height = Int(Double(crop.height) * scale)
            if let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                context.interpolationQuality = .high
                context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
                input = context.makeImage() ?? crop
            } else { input = crop }
        } else { input = crop }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.003
        request.recognitionLanguages = ["en-US"]
        request.customWords = ["CHASE", "GLOW", "GLOWS", "LIMITED", "EDITION"]
        guard (try? VNImageRequestHandler(cgImage: input, orientation: orientation).perform([request])) != nil else { return [] }
        if variantsOnly || includeAlternatives {
            let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            if includeAlternatives {
                let primary = observations.compactMap { $0.topCandidates(1).first?.string }
                if PackageRecognition.recognizeSagaLogo(primary) != nil { return primary }
            }
            return observations.flatMap { observation in
                observation.topCandidates(3).filter { $0.confidence >= 0.3 }.map(\.string)
            }
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

}

struct PackageScanner: View {
    private enum BoxOrientation: String, CaseIterable {
        case vertical = "Vertical"
        case horizontal = "Horizontal"

        var aspectRatio: CGFloat { self == .vertical ? 0.72 : 1 / 0.72 }
    }

    let boxName: String
    var frontOnly = false
    var sealOnly = false
    var customStickerReferences: [StickerSampleReference] = []
    var onCapture: (PackageRecognition, Data?, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = PhotoCapture()
    @State private var result = PackageRecognition()
    @State private var capturedFront: UIImage?
    @State private var frontCropSource: Data?
    @State private var croppingFront = false
    @State private var normalizedGuide: CGRect?
    @State private var boxOrientation = BoxOrientation.vertical
    @State private var takingFrontPhoto = false
    @State private var photoRequest = 0
    @State private var capturing = false
    @State private var delivered = false
    @State private var barcode = ""
    @State private var skippedBarcode = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if frontOnly || skippedBarcode {
                    if !sealOnly {
                        Picker("Box Orientation", selection: $boxOrientation) {
                            ForEach(BoxOrientation.allCases, id: \.self) { orientation in
                                Text(orientation.rawValue).tag(orientation)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .disabled(takingFrontPhoto || capturedFront != nil)
                        .onChange(of: boxOrientation) { _, _ in normalizedGuide = nil }
                    }
                    GeometryReader { geometry in
                        let initial = CameraFraming.normalizedGuide(in: geometry.size, aspectRatio: boxOrientation.aspectRatio)
                        let frame = normalizedGuide ?? initial
                        let guide = CameraFraming.guide(in: geometry.size, normalized: frame)
                        ZStack {
                            Color.black
                            if let capturedFront {
                                Image(uiImage: capturedFront)
                                    .resizable().scaledToFit()
                                    .frame(width: guide.width, height: guide.height)
                                    .position(x: guide.midX, y: guide.midY)
                            } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                FrontPhotoCamera(
                                    request: photoRequest,
                                    normalizedGuide: frame,
                                    onImage: {
                                        capturedFront = $0
                                        takingFrontPhoto = false
                                    },
                                    onError: {
                                        takingFrontPhoto = false
                                        error = "Couldn't take the photo. Try again."
                                    }
                                )
                            } else {
                                ContentUnavailableView("Camera Unavailable", systemImage: "camera")
                            }
                            if capturedFront == nil, UIImagePickerController.isSourceTypeAvailable(.camera) {
                                CameraGuide(viewport: geometry.size, normalizedGuide: $normalizedGuide, initialGuide: initial)
                                    .allowsHitTesting(!takingFrontPhoto)
                            }
                        }.clipped()
                    }
                    Group {
                        if let capturedFront {
                            HStack {
                                Button("Retake") { self.capturedFront = nil; error = nil }
                                Button("Crop Photo", systemImage: "crop") {
                                    guard let data = capturedFront.jpegData(compressionQuality: 0.94) else {
                                        error = "Couldn't prepare the photo."
                                        return
                                    }
                                    frontCropSource = data
                                    croppingFront = true
                                }
                                Spacer()
                                Button("Use Photo") { Task { await processPhoto(capturedFront) } }
                                    .buttonStyle(.borderedProminent)
                            }.disabled(capturing)
                        } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("Take Photo", systemImage: "camera.fill") {
                                error = nil
                                takingFrontPhoto = true
                                photoRequest += 1
                            }.buttonStyle(PopButtonStyle()).disabled(takingFrontPhoto)
                        }
                    }.frame(height: 54).padding(.horizontal)
                    Text("Fit the frame around the box. Tap the preview to focus.")
                        .font(.caption)
                        .opacity(capturedFront == nil ? 1 : 0)
                        .accessibilityHidden(capturedFront != nil)
                } else {
                    LivePackageScanner(camera: camera, onBarcode: { code in
                        guard !delivered else { return }
                        delivered = true
                        camera.scanner?.stopScanning()
                        AudioServicesPlaySystemSound(1057)
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        UIAccessibility.post(notification: .announcement, argument: "Barcode scanned. Turn the package around to photograph the front.")
                        var draft = PackageRecognition(size: FigureSize.standard)
                        draft.rawText = "Barcode Scanned"
                        onCapture(draft, nil, code)
                    }, onUpdate: { result = $0 }, onError: { error = $0 })
                    Text("Point the camera at the barcode.")
                    Button("Continue to Front Photo") {
                        camera.scanner?.stopScanning()
                        skippedBarcode = true
                    }
                }
                if frontOnly || skippedBarcode {
                    ProgressView("Analyzing Photo…").opacity(capturing ? 1 : 0)
                        .accessibilityHidden(!capturing)
                }
                if let error { Text(error).foregroundStyle(.red).padding() }
            }.navigationTitle(boxName)
                .toolbar { Button("Back to Box") { dismiss() }.disabled(capturing) }
                .interactiveDismissDisabled(capturing)
                .sheet(isPresented: $croppingFront) {
                    if let frontCropSource {
                        LogoCropEditor(data: frontCropSource, isFrontPhoto: true) { cropped in
                            if let image = UIImage(data: cropped) { capturedFront = image }
                        }
                    }
                }
        }
    }

    private func processPhoto(_ image: UIImage) async {
        guard !capturing, !delivered else { return }
        capturing = true
        error = nil
        do {
            let (recognized, data) = try await camera.process(image, sealOnly: sealOnly,
                                                               customStickerReferences: customStickerReferences)
            delivered = true
            onCapture(recognized, data, barcode)
        } catch {
            self.error = "Couldn't read the photo. You can take it again. \(error.localizedDescription)"
        }
        capturing = false
    }
}

struct LivePackageScanner: UIViewControllerRepresentable {
    let camera: PhotoCapture
    var onBarcode: (String) -> Void
    var onUpdate: (PackageRecognition) -> Void
    var onError: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onUpdate: onUpdate, onBarcode: onBarcode) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.text(), .barcode(symbologies: [.ean13, .ean8, .upce])], qualityLevel: .accurate, recognizesMultipleItems: true, isGuidanceEnabled: true, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        camera.scanner = scanner
        do { try scanner.startScanning() } catch { onError(error.localizedDescription) }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onUpdate: (PackageRecognition) -> Void
        let onBarcode: (String) -> Void
        init(onUpdate: @escaping (PackageRecognition) -> Void, onBarcode: @escaping (String) -> Void) {
            self.onUpdate = onUpdate
            self.onBarcode = onBarcode
        }
        func update(_ items: [RecognizedItem]) {
            for item in items {
                if case .barcode(let code) = item, let value = code.payloadStringValue { onBarcode(value) }
            }
            let texts = items.compactMap { item -> RecognizedItem.Text? in
                if case .text(let text) = item { return text }
                return nil
            }.sorted { $0.bounds.topLeft.y < $1.bounds.topLeft.y }
            onUpdate(PackageRecognition.recognize(texts.flatMap { $0.transcript.components(separatedBy: .newlines) }))
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
        func dataScanner(_ scanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
        func dataScanner(_ scanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
    }
}


struct FigureSizePicker: View {
    @Binding var size: String

    private var standardSize: Binding<String> {
        Binding(
            get: {
                let displaySize = FigureSize.displayName(size)
                return FigureSize.options.contains(displaySize) ? displaySize : FigureSize.other
            },
            set: { size = $0 }
        )
    }

    var body: some View {
        Picker("Size or Format", selection: standardSize) {
            ForEach(FigureSize.options, id: \.self) { Text($0) }
        }
        if standardSize.wrappedValue == FigureSize.other {
            TextField("Custom Size", text: Binding(
                get: { FigureSize.displayName(size) == FigureSize.other ? "" : size },
                set: { size = $0.isEmpty ? FigureSize.other : $0 }
            ))
        }
    }
}
