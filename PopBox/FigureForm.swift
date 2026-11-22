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
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query private var savedFigures: [Figure]
    @Query(sort: \StickerSample.name) private var stickerSamples: [StickerSample]
    @State private var box: StorageBox?
    @State private var draft = PackageRecognition()
    @State private var photo: Data?
    @State private var seriesLogo: Data?
    @State private var editingLogo = false
    @State private var logoWasAdjusted = false
    @State private var duplicateMessage = ""
    @State private var confirmingDuplicate = false
    @State private var continueAfterDuplicate = false
    @State private var scanning = false
    @State private var creatingBox = false
    @State private var initialized = false
    @State private var finishing = false
    @State private var completed = false
    @State private var savedCount = 0
    @State private var error: String?
    @State private var stickerText = ""
    @State private var barcodeDetails = ""
    @State private var barcode = ""
    @State private var catalogURL = ""
    @State private var catalog = false
    @State private var openCatalogAfterScan = false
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
                        Label("Caja terminada", systemImage: "checkmark.circle.fill").font(.title2)
                        Text("\(savedCount) figuras guardadas en \(box?.name ?? "la caja").")
                        Button("Armar otra caja") { box = nil; savedCount = 0; completed = false }.buttonStyle(PopButtonStyle())
                        Button("Listo") { dismiss() }
                    }
                } else if let box {
                    Section {
                        Label(box.name, systemImage: "shippingbox.fill").font(.title2.bold())
                        Text("\(savedCount) añadidos en esta sesión").foregroundStyle(.secondary)
                    }
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260)
                    }
                    Button(hasDraft ? "Volver a escanear" : "Escanear siguiente Funko", systemImage: "camera.fill") {
                        frontOnly = false
                        variantsOnly = false
                        Task { await openCamera() }
                    }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
                    if lookingUp {
                        Label("Código leído. Voltea el producto para fotografiar el frente.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityAddTraits(.updatesFrequently)
                        ProgressView("Consultando los detalles del código…")
                    }
                    if hasDraft {
                        if photo != nil || !draft.stickerCandidates.isEmpty || reviewedStickerCount > 0 {
                            Section("Revisión de stickers") {
                                let detected = reviewedStickerCount + draft.stickerCandidates.count
                                Text(detected == 1 ? "1 sticker detectado" : "\(detected) stickers detectados")
                                    .font(.headline)
                                    .accessibilityAddTraits(.updatesFrequently)
                                if let candidate = draft.stickerCandidates.first {
                                    Text("Revisando \(reviewedStickerCount + 1) de \(detected)")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    stickerReviewRow(candidate)
                                        .id(candidate.id)
                                } else if detected > 0 {
                                    Text(confirmedStickerCount == 1
                                         ? "1 sticker confirmado"
                                         : "\(confirmedStickerCount) stickers confirmados")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button("Leer sello Chase / Glow de cerca", systemImage: "viewfinder") {
                            variantsOnly = true
                            frontOnly = true
                            Task { await openCamera() }
                        }
                        Button("Añadir o actualizar foto frontal") { variantsOnly = false; frontOnly = true; Task { await openCamera() } }
                        Section("Logo de la saga") {
                            if let data = seriesLogo, let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 100)
                                NavigationLink("Buscar por este logo") { LogoMatches(reference: data) }
                            }
                            Button("Ajustar recorte del logo") { editingLogo = true }.disabled(photo == nil)
                            Text("Revisa el recorte sugerido antes de guardar.").font(.caption)
                        }
                        Section("Catálogo") {
                            TextField("Código de barras", text: $barcode)
                            Text("Detalles del código de barras")
                            TextEditor(text: $barcodeDetails).frame(minHeight: 130)
                                .accessibilityLabel("Detalles del código de barras")
                            Button("Buscar ficha en Funko.com") { catalog = true }
                            if !catalogURL.isEmpty, let url = URL(string: catalogURL) { Link("Ficha importada", destination: url) }
                        }
                        Section("Confirma los datos") {
                            TextField("Personaje", text: $draft.name)
                            TextField("Serie o saga", text: $draft.saga)
                            TextField("Número", text: $draft.number)
                            TextField("Año", text: $draft.year).keyboardType(.numberPad)
                            FigureSizePicker(size: $draft.size)
                        }
                        Section("Variantes y stickers") {
                            NavigationLink("Catálogo de stickers") { StickerReferenceGallery() }
                            if photo != nil {
                                Button("Señalar otro en la foto", systemImage: "crop") {
                                    selectingStickerFromPhoto = true
                                    addingStickerSample = true
                                }
                            }
                            ForEach(variants, id: \.self) { tag in
                                Toggle(tag, isOn: Binding(get: { draft.tags.contains(tag) }, set: { selected in
                                    if selected { draft.tags.insert(tag) } else { draft.tags.remove(tag) }
                                }))
                            }
                            TextField("Otro sticker", text: $stickerText).focused($stickerEntryFocused)
                            Button("Añadir sticker") {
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
                        Section("Detalles de stickers") {
                            TextEditor(text: $draft.stickerDetails).frame(minHeight: 100)
                            Text("Texto y logos detectados en la foto. Revisa las sugerencias antes de guardar.").font(.caption)
                        }
                        Text("Revisa los datos sugeridos y los stickers que no se vean en la foto.").font(.caption).foregroundStyle(.secondary)
                        Button("Confirmar y escanear siguiente", systemImage: "checkmark.circle.fill") { save(next: true) }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear).disabled(!canSave)
                        Button("Guardar este y terminar caja") { save(next: false) }.buttonStyle(PopButtonStyle(primary: false)).disabled(!canSave)
                    } else {
                        Button("Añadir manualmente") { draft.rawText = "Entrada manual" }
                    }
                    Button("Terminar caja") { finish() }
                } else {
                    Section("¿Qué caja vas a armar?") {
                        ForEach(boxes) { candidate in
                            Button(candidate.name) {
                                box = candidate
                                Task { await openCamera() }
                            }
                        }
                        Button("Crear caja", systemImage: "plus") { creatingBox = true }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }
            .popScreen()
            .disabled(lookingUp)
            .navigationTitle(completed ? "Lote guardado" : "Armar caja")
            .toolbar { Button("Cerrar") { if hasDraft { finishing = true } else { dismiss() } }.disabled(lookingUp) }
            .interactiveDismissDisabled(hasDraft || lookingUp)
            .confirmationDialog("Hay una figura sin guardar", isPresented: $finishing) {
                Button("Guardar y terminar") { save(next: false) }.disabled(!canSave)
                Button("Descartar esta figura y terminar", role: .destructive) { resetDraft(); completed = true }
                Button("Seguir editando", role: .cancel) {}
            }
            .alert("Ya tienes este número", isPresented: $confirmingDuplicate) {
                Button("Guardar otro ejemplar") { save(next: continueAfterDuplicate, allowDuplicate: true) }
                Button("Volver a revisar", role: .cancel) {}
            } message: { Text(duplicateMessage) }
            .task {
                guard !initialized else { return }
                initialized = true
                box = initialBox
                if box != nil { await openCamera() }
            }
            .sheet(isPresented: $editingLogo) {
                if let photo { LogoCropEditor(data: photo) { seriesLogo = $0; logoWasAdjusted = true } }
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
                FunkoCatalog(query: barcode, fallbackQuery: [draft.saga, draft.name, draft.number].filter { !$0.isEmpty }.joined(separator: " ")) { fields in
                    draft.name = fields.name
                    draft.saga = fields.saga
                    draft.number = fields.number
                    if fields.plus { draft.size = "Plus" }
                    catalogURL = fields.url
                }
            }
            .sheet(isPresented: $creatingBox) { BoxForm() }
            .sheet(isPresented: $scanning, onDismiss: {
                if openCatalogAfterScan {
                    openCatalogAfterScan = false
                    Task { await lookupBarcode() }
                }
            }) {
                PackageScanner(boxName: box?.name ?? "Caja", frontOnly: frontOnly, sealOnly: variantsOnly,
                               customStickerReferences: stickerSamples.map { StickerSampleReference(name: $0.name, matchWord: $0.matchWord, imageData: $0.imageData) }) { result, data, code in
                    if variantsOnly {
                        draft.tags.formUnion(result.tags)
                        draft.stickerDetails = [draft.stickerDetails, result.stickerDetails].filter { !$0.isEmpty }.joined(separator: "\n")
                        let rescanned = Set(result.stickerCandidates.map(\.label))
                        let rescannedEdition = !rescanned.isDisjoint(with: PackageRecognition.editionSealTags)
                        draft.stickerCandidates.removeAll { rescanned.contains($0.label) }
                        draft.stickerCandidates.append(contentsOf: result.stickerCandidates)
                        error = rescannedEdition || !result.tags.isDisjoint(with: PackageRecognition.editionSealTags)
                            ? nil : "No se leyó Chase ni Glow. Acerca el sello, enfoca y evita reflejos."
                        variantsOnly = false
                        scanning = false
                        return
                    }
                    if let data {
                        photo = data
                        logoWasAdjusted = false
                        if !result.name.isEmpty { draft.name = result.name }
                        if !result.saga.isEmpty { draft.saga = result.saga }
                        if !result.number.isEmpty { draft.number = result.number }
                        if result.size != "Por confirmar" { draft.size = result.size }
                        draft.rawText = result.rawText
                        draft.tags.formUnion(result.tags)
                        seriesLogo = existingSeriesLogo ?? SeriesLogo.crop(data)
                        draft.stickerDetails = result.stickerDetails
                        reviewedStickerCount = 0
                        confirmedStickerCount = 0
                        draft.stickerCandidates = result.stickerCandidates
                        scanning = false
                        return
                    }
                    barcode = code
                    catalogURL = ""
                    draft = result
                    photo = data
                    openCatalogAfterScan = true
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
                Text("¿Es \(candidate.label)?").font(.headline)
                HStack {
                    Button("Confirmar") { resolveSticker(candidate, as: candidate.label) }
                    Menu("Corregir") {
                        Menu("Elegir otro sticker") {
                            ForEach(variants.filter { $0 != candidate.label }, id: \.self) { label in
                                Button(label) { resolveSticker(candidate, as: label) }
                            }
                        }
                        Button("Agregar al catálogo", systemImage: "camera") {
                            stickerSampleCandidate = candidate
                            addingStickerSample = true
                        }
                        Button("No es un sticker", role: .destructive) {
                            resolveSticker(candidate, as: nil)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func resolveSticker(_ candidate: StickerCandidate, as label: String?) {
        guard draft.stickerCandidates.first?.id == candidate.id else { return }
        if let label {
            draft.tags.insert(label)
            confirmedStickerCount += 1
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
                    "Código: " + barcode,
                    "Producto: " + product.title,
                    product.brand.map { "Marca: " + $0 },
                    product.description,
                    product.category.map { "Categoría: " + $0 },
                    product.model.map { "Modelo: " + $0 }
                ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                catalogURL = product.officialURL?.absoluteString ?? ""
                error = nil
            } else {
                barcodeDetails = "Código: " + barcode + "\nSin coincidencia en el catálogo."
                error = "Código sin coincidencia. Puedes buscar en Funko o completar los datos."
            }
        } catch {
            barcodeDetails = "Código: " + barcode + "\nConsulta no disponible. Puedes reintentar más tarde."
        }
        lookingUp = false
        frontOnly = true
        await openCamera()
    }
    private func resetDraft() { logoWasAdjusted = false; seriesLogo = nil; variantsOnly = false; barcodeDetails = ""; frontOnly = false; draft = PackageRecognition(); reviewedStickerCount = 0; confirmedStickerCount = 0; photo = nil; stickerText = ""; barcode = ""; catalogURL = "" }
    private func finish() { if hasDraft { finishing = true } else { completed = true } }
    private var existingSeriesLogo: Data? {
        let key = SeriesLogo.sagaIdentity(draft.saga)
        guard !key.isEmpty else { return nil }
        return savedFigures.first {
            SeriesLogo.sagaIdentity($0.saga) == key && $0.seriesLogoData != nil
        }?.seriesLogoData
    }

    private func save(next: Bool, allowDuplicate: Bool = false) {
        guard canSave else { return }
        let sagaKey = SeriesLogo.sagaIdentity(draft.saga)
        let numberKey = SeriesLogo.sagaKey(draft.number)
        if !allowDuplicate, !numberKey.isEmpty, let existing = savedFigures.first(where: { figure in
            guard SeriesLogo.sagaKey(figure.number) == numberKey else { return false }
            if !sagaKey.isEmpty && SeriesLogo.sagaIdentity(figure.saga) == sagaKey { return true }
            return seriesLogo.map { $0 == figure.seriesLogoData } ?? false
        }) {
            let location = existing.box?.name ?? "Sin caja"
            let stickers = existing.tags.isEmpty ? "" : " · " + existing.tags.joined(separator: ", ")
            duplicateMessage = "\(existing.name) #\(existing.number) · \(location)\(stickers). Guarda otro ejemplar si es una copia o una variante distinta."
            continueAfterDuplicate = next
            confirmingDuplicate = true
            return
        }
        let figure = Figure(name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines), saga: draft.saga, number: draft.number, size: draft.size, tags: draft.tags.sorted(), box: box)
        figure.year = draft.year.trimmingCharacters(in: .whitespacesAndNewlines)
        figure.photoData = photo
        figure.seriesLogoData = logoWasAdjusted ? seriesLogo : (existingSeriesLogo ?? seriesLogo)
        figure.stickerDetails = draft.stickerDetails
        figure.barcode = barcode
        figure.barcodeDetails = barcodeDetails
        figure.catalogURL = catalogURL
        context.insert(figure)
        do {
            try context.save()
            savedCount += 1
            resetDraft()
            error = nil
            if next { Task { await openCamera() } } else { completed = true }
        } catch {
            context.delete(figure)
            self.error = "No se pudo guardar. Tu captura sigue aquí. \(error.localizedDescription)"
        }
    }
    @MainActor private func openCamera() async {
        guard DataScannerViewController.isSupported else {
            error = "Este dispositivo no admite el escáner. Usa Añadir manualmente."
            return
        }
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted, DataScannerViewController.isAvailable else {
            error = "Activa el permiso de cámara en Ajustes para escanear."
            return
        }
        error = nil
        scanning = true
    }
}

@MainActor final class PhotoCapture: ObservableObject {
    weak var scanner: DataScannerViewController?
    func process(_ image: UIImage, sealOnly: Bool = false,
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
            let sealRegion = sealOnly ? CGRect(x: 0, y: 0, width: 1, height: 1)
                : CGRect(x: 0.64, y: 0.73, width: 0.36, height: 0.27)
            if let pixels = CGImageSourceCreateWithData(data as CFData, nil),
               let front = CGImageSourceCreateImageAtIndex(pixels, 0, nil) {
                if let number = Self.readNumberCorner(front) {
                    result.number = number
                }
                if !sealOnly {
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
                    result.addEditionSeal("Chase", detail: "Sello Chase detectado por su diseño")
                }
            }
            let visual = VisualStickerRecognition.recognize(data: data, text: observations, sealRegion: sealRegion,
                                                             customReferences: customStickerReferences)
            let visualSeals = visual.labels.intersection(PackageRecognition.editionSealTags)
            if let seal = visualSeals.first, visualSeals.count == 1, seal != "Chase" || !result.hasPieceCountSeal {
                result.addEditionSeal(seal, detail: "Sello \(seal) detectado por su diseño")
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
            }
            let pendingLabels = Set(candidates.map(\.label))
            result.tags.subtract(pendingLabels)
            if pendingLabels.contains(where: { label in
                StickerReference.all.contains { $0.title == label && $0.labels.contains("Exclusive") }
            }) {
                result.tags.remove("Exclusive")
            }
            for candidate in candidates where !result.stickerCandidates.contains(where: { $0.overlaps(candidate) }) {
                result.stickerCandidates.append(candidate)
            }
            let otherVisualDetails = visual.details.split(separator: "\n").filter { line in
                !PackageRecognition.editionSealTags.contains { line.hasPrefix("Logo visual: \($0) ") }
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
    let boxName: String
    var frontOnly = false
    var sealOnly = false
    var customStickerReferences: [StickerSampleReference] = []
    var onCapture: (PackageRecognition, Data?, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = PhotoCapture()
    @State private var result = PackageRecognition()
    @State private var capturedFront: UIImage?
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
                    GeometryReader { geometry in
                        let guide = CameraFraming.guide(in: geometry.size)
                        ZStack {
                            Color.black
                            if let capturedFront {
                                Image(uiImage: capturedFront)
                                    .resizable().scaledToFit()
                                    .frame(width: guide.width, height: guide.height)
                            } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                FrontPhotoCamera(
                                    request: photoRequest,
                                    onImage: { capturedFront = $0 },
                                    onError: { error = "No se pudo tomar la foto. Intenta de nuevo." }
                                )
                            } else {
                                ContentUnavailableView("Cámara no disponible", systemImage: "camera")
                            }
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(PopTheme.mint, lineWidth: 3)
                                .frame(width: guide.width, height: guide.height)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }.clipped()
                    }
                    Group {
                        if let capturedFront {
                            HStack {
                                Button("Repetir") { self.capturedFront = nil; error = nil }
                                Spacer()
                                Button("Usar foto") { Task { await processPhoto(capturedFront) } }
                                    .buttonStyle(.borderedProminent)
                            }.disabled(capturing)
                        } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("Tomar foto", systemImage: "camera.fill") {
                                error = nil
                                photoRequest += 1
                            }.buttonStyle(PopButtonStyle())
                        }
                    }.frame(height: 54).padding(.horizontal)
                    Text("Encaja el frente del Funko dentro del rectángulo.")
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
                        UIAccessibility.post(notification: .announcement, argument: "Código leído. Voltea el producto para fotografiar el frente.")
                        var draft = PackageRecognition()
                        draft.rawText = "Código escaneado"
                        onCapture(draft, nil, code)
                    }, onUpdate: { result = $0 }, onError: { error = $0 })
                    Text("Apunta al código de barras.")
                    Button("Continuar con foto frontal") {
                        camera.scanner?.stopScanning()
                        skippedBarcode = true
                    }
                }
                if frontOnly || skippedBarcode {
                    ProgressView("Leyendo la foto…").opacity(capturing ? 1 : 0)
                        .accessibilityHidden(!capturing)
                }
                if let error { Text(error).foregroundStyle(.red).padding() }
            }.navigationTitle(boxName)
                .toolbar { Button("Volver a la caja") { dismiss() }.disabled(capturing) }
                .interactiveDismissDisabled(capturing)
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
            self.error = "No se pudo leer la foto. Puedes volver a tomarla. \(error.localizedDescription)"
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
    private static let sizes = ["Por confirmar", "Estándar", "Plus", "6 pulgadas",
                                "10 pulgadas", "18 pulgadas", "Multipack", "Otro"]

    private var standardSize: Binding<String> {
        Binding(
            get: { Self.sizes.contains(size) ? size : "Otro" },
            set: { size = $0 }
        )
    }

    var body: some View {
        Picker("Tamaño o formato", selection: standardSize) {
            ForEach(Self.sizes, id: \.self) { Text($0) }
        }
        if standardSize.wrappedValue == "Otro" {
            TextField("Tamaño personalizado", text: Binding(
                get: { size == "Otro" ? "" : size },
                set: { size = $0.isEmpty ? "Otro" : $0 }
            ))
        }
    }
}
