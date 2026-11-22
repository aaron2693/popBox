import Foundation
import UIKit
import Vision
import SwiftUI
import SwiftData

struct StickerReference: Identifiable {
    let id: String
    let title: String
    let labels: Set<String>

    static let all: [Self] = [
        .init(id: "sticker-chase", title: "Chase", labels: ["Chase"]),
        .init(id: "sticker-glow", title: "Glow in the Dark", labels: ["Glow in the Dark"]),
        .init(id: "sticker-gamestop", title: "GameStop", labels: ["GameStop", "Exclusive"]),
        .init(id: "sticker-hottopic", title: "Hot Topic", labels: ["Hot Topic", "Exclusive"]),
        .init(id: "sticker-fye", title: "FYE", labels: ["FYE", "Exclusive"]),
        .init(id: "sticker-target", title: "Target", labels: ["Target", "Exclusive"])
    ]
}

struct StickerSampleReference: Sendable {
    let name: String
    let matchWord: String
    let imageData: Data
}

/// On-device comparison against bundled photographs, not an authenticity check.
/// Revision is pinned because feature-print distance scales differ across revisions.
enum VisualStickerRecognition {
    struct Template {
        let reference: StickerReference
        let print: VNFeaturePrintObservation
    }
    private static let templates: [Template] = StickerReference.all.compactMap { reference in
        guard let image = UIImage(named: reference.id)?.cgImage,
              let feature = try? featurePrint(image) else { return nil }
        return Template(reference: reference, print: feature)
    }

    private static let chaseMatcher = UIImage(named: "sticker-chase")?.cgImage.flatMap {
        ChaseBadgeMatcher(reference: $0)
    }

    static func detectsChaseBadge(in image: CGImage, region: CGRect) -> Bool {
        guard let chaseMatcher else { return false }
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        for candidate in ChaseBadgeMatcher.nameplateCandidates(in: image, region: region) {
            let bounds = candidate.integral.intersection(frame)
            if let badge = image.cropping(to: bounds), chaseMatcher.similarity(to: badge) >= 0.46, ChaseBadgeMatcher.hasGoldInk(badge) {
                return true
            }
        }

        let request = VNDetectContoursRequest()
        request.maximumImageDimension = 1024
        request.detectsDarkOnLight = true
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let contours = request.results?.first else { return false }

        var candidates: [CGRect] = []
        func collect(_ contour: VNContour) {
            let box = contour.normalizedPath.boundingBox
            let width = box.width * frame.width
            let height = box.height * frame.height
            if region.contains(CGPoint(x: box.midX, y: 1 - box.midY)),
               width >= 35, height >= 35, max(width, height) < min(frame.width, frame.height) * 0.28,
               (0.72...1.38).contains(width / height) {
                candidates.append(CGRect(x: box.minX * frame.width, y: (1 - box.maxY) * frame.height,
                                         width: width, height: height))
            }
            for child in contour.childContours { collect(child) }
        }
        for contour in contours.topLevelContours { collect(contour) }

        // Test the outline and a slightly larger crop to account for nested rings.
        let prioritized = candidates.sorted { $0.width * $0.height > $1.width * $1.height }
        for region in prioritized.prefix(72) {
            for padding in [0.0, 0.08] {
                let crop = region.insetBy(dx: -region.width * padding, dy: -region.height * padding)
                    .integral.intersection(frame)
                if let badge = image.cropping(to: crop), chaseMatcher.similarity(to: badge) >= 0.46, ChaseBadgeMatcher.hasGoldInk(badge) {
                    return true
                }
            }
        }
        return false
    }

    private static func featurePrint(_ image: CGImage) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        request.imageCropAndScaleOption = .scaleFit
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }

    static func recognize(data: Data, text: [VNRecognizedTextObservation], sealRegion: CGRect,
                          customReferences: [StickerSampleReference] = []) -> StickerRecognition {
        guard let image = UIImage(data: data)?.cgImage else { return StickerRecognition() }
        guard !templates.isEmpty || !customReferences.isEmpty else {
            return StickerRecognition(details: "Comparación visual no disponible. Revisa los stickers manualmente.")
        }
        // Contours find badges even when their lettering cannot be read.
        let contours = VNDetectContoursRequest()
        contours.maximumImageDimension = 512
        contours.detectsDarkOnLight = true
        try? VNImageRequestHandler(cgImage: image).perform([contours])
        var regions: [CGRect] = []
        func append(_ rect: CGRect) {
            let rect = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isNull, rect.width > 0.025, rect.height > 0.025,
                  rect.width < 0.65, rect.height < 0.65,
                  rect.width * rect.height > 0.0015 else { return }
            let ratio = rect.width * CGFloat(image.width) / (rect.height * CGFloat(image.height))
            guard (0.45...4.8).contains(ratio), !regions.contains(where: {
                abs($0.midX-rect.midX) < 0.015 && abs($0.midY-rect.midY) < 0.015 && abs($0.width-rect.width) < 0.025
            }) else { return }
            regions.append(rect)
        }
        // Traverse nested contours: window frames often contain the sticker outline.
        func visit(_ contour: VNContour, depth: Int) {
            guard depth < 5 else { return }
            let rect = contour.normalizedPath.boundingBox
            append(rect.insetBy(dx: -rect.width * 0.05, dy: -rect.height * 0.05))
            for child in contour.childContours { visit(child, depth: depth + 1) }
        }
        for contour in contours.results?.first?.topLevelContours ?? [] { visit(contour, depth: 0) }
        // Text regions provide additional candidates if reflections break a logo outline.
        for observation in text.prefix(30) {
            let rect = observation.boundingBox
            for multiplier: CGFloat in [2, 4] {
                append(CGRect(x: rect.midX - rect.width * 0.7,
                              y: rect.midY - rect.height * multiplier / 2,
                              width: rect.width * 1.4, height: rect.height * multiplier))
            }
        }
        var matches: [(reference: StickerReference, distance: Float, rect: CGRect)] = []
        let customTemplates: [(String, VNFeaturePrintObservation)] = customReferences.compactMap { reference in
            guard let sample = UIImage(data: reference.imageData)?.cgImage,
                  let print = try? featurePrint(sample) else { return nil }
            return (reference.name, print)
        }
        var customMatches: [(name: String, distance: Float, rect: CGRect)] = []
        var textMatches: [(name: String, rect: CGRect)] = []
        for reference in customReferences {
            let word = reference.matchWord.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { continue }
            for observation in text where
                observation.topCandidates(1).first?.string.localizedCaseInsensitiveContains(word) == true {
                textMatches.append((reference.name, observation.boundingBox))
            }
        }
        let started = Date()
        // Prioritize badge-sized regions over tiny lettering; bound the capture latency.
        for region in regions.sorted(by: { abs($0.width * $0.height - 0.015) < abs($1.width * $1.height - 0.015) }).prefix(90) {
            if Date().timeIntervalSince(started) > 7 { break }
            let pixels = CGRect(x: region.minX * CGFloat(image.width),
                                y: (1-region.maxY) * CGFloat(image.height),
                                width: region.width * CGFloat(image.width),
                                height: region.height * CGFloat(image.height)).integral
            guard pixels.width >= 30, pixels.height >= 30,
                  let crop = image.cropping(to: pixels), let feature = try? featurePrint(crop) else { continue }
            let scores: [(Template, Float)] = templates.compactMap { template in
                var distance: Float = 0
                guard (try? feature.computeDistance(&distance, to: template.print)) != nil else { return nil }
                return (template, distance)
            }.sorted { $0.1 < $1.1 }
            let customScores = regionCustomScores(feature, templates: customTemplates)
            if let best = customScores.first, best.distance < 0.35,
               customScores.count == 1 || customScores[1].distance - best.distance > 0.06 {
                customMatches.append((best.name, best.distance, region))
            }
            guard let best = scores.first, best.1 < 0.35,
                  scores.count == 1 || scores[1].1 - best.1 > 0.08 else { continue }
            if best.0.reference.id == "sticker-chase" { continue }
            if !best.0.reference.labels.isDisjoint(with: PackageRecognition.editionSealTags),
               !sealRegion.contains(CGPoint(x: region.midX, y: 1 - region.midY)) { continue }
            matches.append((best.0.reference, best.1, region))
        }
        var result = StickerRecognition()
        for match in matches {
            result.labels.formUnion(match.reference.labels)
        }
        let visualMatches = matches.map { (name: $0.reference.title, distance: $0.distance, rect: $0.rect) }
            + customMatches
        for match in visualMatches.sorted(by: { $0.distance < $1.distance }) {
            if let candidate = candidate(match.name, in: image, region: match.rect),
               !result.candidates.contains(where: { $0.label == candidate.label && $0.overlaps(candidate) }) {
                result.candidates.append(candidate)
            }
        }
        for match in textMatches {
            result.labels.insert(match.name)
            if let candidate = candidate(match.name, in: image, region: match.rect) {
                result.candidates.append(candidate)
            }
        }
        let labels = Set(result.candidates.map(\.label))
        result.details = labels.isEmpty
            ? "Sin coincidencias claras. Revisa los stickers manualmente."
            : "Posibles stickers: " + labels.sorted().joined(separator: ", ")
        return result
    }

    private static func regionCustomScores(_ feature: VNFeaturePrintObservation,
                                           templates: [(String, VNFeaturePrintObservation)]) -> [(name: String, distance: Float)] {
        templates.compactMap { name, sample -> (name: String, distance: Float)? in
            var distance: Float = 0
            guard (try? feature.computeDistance(&distance, to: sample)) != nil else { return nil }
            return (name, distance)
        }.sorted { $0.distance < $1.distance }
    }

    static func candidate(_ label: String, in image: CGImage, region: CGRect) -> StickerCandidate? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixels = CGRect(x: region.minX * width, y: (1 - region.maxY) * height,
                            width: region.width * width, height: region.height * height)
        let side = min(ceil(max(pixels.width, pixels.height) * 1.12), min(width, height))
        guard side > 0 else { return nil }
        let square = CGRect(x: floor(min(max(0, pixels.midX - side / 2), width - side)),
                            y: floor(min(max(0, pixels.midY - side / 2), height - side)),
                            width: side, height: side)
        guard let crop = image.cropping(to: square),
              let photo = UIImage(cgImage: crop).jpegData(compressionQuality: 0.85) else { return nil }
        return StickerCandidate(label: label, photo: photo, region: region)
    }
}

struct StickerReferenceGallery: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StickerSample.name) private var samples: [StickerSample]
    @State private var adding = false
    var body: some View {
        List {
            Section {
                Text("Cada sticker del catálogo tiene una foto cuadrada de muestra. El OCR usa la palabra opcional; la foto sirve para sugerir coincidencias visuales. Confirma siempre la sugerencia antes de guardarla.")
            }
            ForEach(StickerReference.all) { reference in
                HStack(spacing: 16) {
                    Image(reference.id).resizable().scaledToFit().frame(width: 100, height: 90)
                    Text(reference.title)
                }.padding(.vertical, 6)
            }
            Section("Acerca de las referencias") {
                Text("Las seis referencias incluidas vienen con la app. Tus muestras se guardan en este iPhone. La comparación visual sugiere diseños parecidos y no comprueba autenticidad.")
                Link("Fuente de las imágenes", destination: URL(string: "https://www.ebay.com/itm/224598130852")!)
            }
            Section("Mis stickers") {
                ForEach(samples) { sample in
                    HStack(spacing: 12) {
                        if let image = UIImage(data: sample.imageData) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        VStack(alignment: .leading) {
                            Text(sample.name).font(.headline)
                            if !sample.matchWord.isEmpty { Text("OCR: \(sample.matchWord)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }.onDelete { offsets in
                    for index in offsets { context.delete(samples[index]) }
                    try? context.save()
                }
            }
        }.popScreen().navigationTitle("Catálogo de stickers")
            .toolbar { Button("Añadir", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) { StickerSampleCaptureView() }
    }
}

struct StickerSampleCaptureView: View {
    let frontPhoto: Data?
    var onSaved: (String) -> Void = { _ in }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var samples: [StickerSample]
    @State private var name = ""
    @State private var selectingFromFront: Bool
    @State private var cropCenter = CGPoint(x: 0.75, y: 0.8)
    @State private var cropFraction = 0.22
    @State private var matchWord = ""
    @State private var request = 0
    @State private var image: UIImage?
    @State private var cameraError = false
    @State private var saveError: String?

    init(initialName: String = "", initialPhoto: Data? = nil, frontPhoto: Data? = nil,
         onSaved: @escaping (String) -> Void = { _ in }) {
        self.frontPhoto = frontPhoto
        _selectingFromFront = State(initialValue: frontPhoto != nil)
        _image = State(initialValue: initialPhoto.flatMap { UIImage(data: $0) })
        self.onSaved = onSaved
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Datos del sticker") {
                    TextField("Nombre del sticker", text: $name)
                    TextField("Palabra que Vision puede leer (opcional)", text: $matchWord)
                }
                Section("Foto cuadrada de muestra") {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                        if frontPhoto != nil {
                            Button("Ajustar recorte") {
                                self.image = nil
                                selectingFromFront = true
                            }
                        }
                        Button("Tomar foto de cerca") { self.image = nil }
                    } else if selectingFromFront, let frontPhoto, let front = UIImage(data: frontPhoto) {
                        frontPhotoPicker(front)
                        Button("Usar cámara", systemImage: "camera") { selectingFromFront = false }
                    } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        ZStack {
                            StickerSampleCamera(request: request, onImage: { self.image = Self.squareCrop($0) }, onError: { cameraError = true })
                            RoundedRectangle(cornerRadius: 8).strokeBorder(PopTheme.mint, lineWidth: 3).frame(width: 190, height: 190).allowsHitTesting(false)
                        }.frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 12))
                        Button("Tomar foto", systemImage: "camera.fill") { request += 1 }
                    } else {
                        Text("La cámara no está disponible en este dispositivo.").foregroundStyle(.secondary)
                    }
                    Text("Centra un solo sticker y llena el recuadro. Una muestra funciona mejor si no hay reflejos.").font(.caption).foregroundStyle(.secondary)
                }
                if cameraError { Text("No se pudo abrir la cámara. Revisa el permiso de cámara en Ajustes.").foregroundStyle(.red) }
                if let saveError { Text(saveError).foregroundStyle(.red) }
            }
            .navigationTitle("Nuevo sticker")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image == nil)
                }
            }
        }
    }

    private func frontPhotoPicker(_ front: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Toca el sticker y ajusta el tamaño del recuadro.").font(.caption)
            Image(uiImage: front).resizable().scaledToFit()
                .overlay {
                    GeometryReader { geometry in
                        let frame = geometry.size
                        let side = min(frame.width, frame.height) * cropFraction
                        let rect = cropRect(in: frame, side: side)
                        Rectangle().strokeBorder(PopTheme.mint, lineWidth: 3)
                            .frame(width: side, height: side)
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                        Color.clear.contentShape(Rectangle()).gesture(
                            DragGesture(minimumDistance: 0).onChanged { gesture in
                                guard frame.width > 0, frame.height > 0 else { return }
                                cropCenter = CGPoint(x: gesture.location.x / frame.width,
                                                     y: gesture.location.y / frame.height)
                            }
                        )
                    }
                }
            Slider(value: $cropFraction, in: 0.05...0.65).accessibilityLabel("Tamaño del recorte")
            Button("Usar recorte") {
                guard let pixels = front.cgImage else { return }
                let size = CGSize(width: pixels.width, height: pixels.height)
                let side = floor(min(size.width, size.height) * cropFraction)
                guard side > 0, let cropped = pixels.cropping(to: cropRect(in: size, side: side).integral) else { return }
                image = Self.squareCrop(UIImage(cgImage: cropped))
                selectingFromFront = false
            }
        }
        .buttonStyle(.borderless)
    }

    private func cropRect(in size: CGSize, side: CGFloat) -> CGRect {
        CGRect(x: min(max(0, size.width * cropCenter.x - side / 2), size.width - side),
               y: min(max(0, size.height * cropCenter.y - side / 2), size.height - side),
               width: side, height: side)
    }

    private func save() {
        guard let image, let data = image.jpegData(compressionQuality: 0.92) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanWord = matchWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = samples.first { $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame }
        let sample: StickerSample
        let oldSample = existing.map { (matchWord: $0.matchWord, imageData: $0.imageData) }
        if let existing {
            existing.matchWord = cleanWord
            existing.imageData = data
            sample = existing
        } else {
            sample = StickerSample(name: cleanName, matchWord: cleanWord, imageData: data)
            context.insert(sample)
        }
        do {
            try context.save()
            onSaved(sample.name)
            dismiss()
        } catch {
            if let oldSample {
                sample.matchWord = oldSample.matchWord
                sample.imageData = oldSample.imageData
            } else {
                context.delete(sample)
            }
            saveError = "No se pudo guardar la muestra: \(error.localizedDescription)"
        }
    }

    private static func squareCrop(_ source: UIImage) -> UIImage {
        guard let cg = source.cgImage else { return source }
        let side = min(cg.width, cg.height)
        let rect = CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)
        guard let crop = cg.cropping(to: rect) else { return source }
        return UIImage(cgImage: crop, scale: source.scale, orientation: source.imageOrientation)
    }
}

private struct StickerSampleCamera: UIViewControllerRepresentable {
    let request: Int
    var onImage: (UIImage) -> Void
    var onError: () -> Void
    func makeUIViewController(context: Context) -> CameraViewController { CameraViewController(initialRequest: request) }
    func updateUIViewController(_ controller: CameraViewController, context: Context) {
        controller.onImage = onImage
        controller.onError = onError
        controller.capture(request: request)
    }
    static func dismantleUIViewController(_ controller: CameraViewController, coordinator: ()) { controller.stop() }
}
