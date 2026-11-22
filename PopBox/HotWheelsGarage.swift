import AVFoundation
import SwiftData
import SwiftUI
import Vision

@Model final class DieCastCar {
    var name: String
    var series: String
    var variant: String
    var box: String
    var compartment: String
    @Attribute(.externalStorage) var photoData: Data?

    init(name: String, series: String, variant: String, box: String, compartment: String, photoData: Data?) {
        self.name = name
        self.series = series
        self.variant = variant
        self.box = box
        self.compartment = compartment
        self.photoData = photoData
    }
}

struct HotWheelsGarage: View {
    let onCollections: () -> Void
    @Query(sort: \DieCastCar.name) private var cars: [DieCastCar]
    @Environment(\.modelContext) private var context
    @State private var query = ""
    @State private var adding = false
    @State private var editing: DieCastCar?
    @State private var deleting: DieCastCar?
    @State private var error: String?

    private var visibleCars: [DieCastCar] {
        cars.filter { car in
            car.modelContext != nil && !car.isDeleted &&
                (query.isEmpty || [car.name, car.series, car.variant, car.box, car.compartment]
                    .contains { $0.localizedStandardContains(query) })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Add Car", systemImage: "plus") { adding = true }
                        .buttonStyle(PopButtonStyle())
                        .listRowBackground(Color.clear)
                }
                Section("Saved Cars") {
                    if visibleCars.isEmpty {
                        Text(query.isEmpty ? "Scan an example or add a car from your collection." : "No matching cars.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleCars) { car in
                        Button { editing = car } label: {
                            HStack(spacing: 12) {
                                Group {
                                    if let data = car.photoData, let image = UIImage(data: data) {
                                        Image(uiImage: image).resizable().scaledToFit()
                                    } else {
                                        Image(systemName: "car.side.fill").foregroundStyle(PopTheme.coral)
                                    }
                                }
                                .frame(width: 64, height: 50)
                                .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(car.name).font(.headline)
                                    let details = [car.series, car.variant].filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !details.isEmpty {
                                        Text(details).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    let location = [car.box, car.compartment].filter { !$0.isEmpty }.joined(separator: " · ")
                                    Label(location.isEmpty ? "No Location" : location, systemImage: "shippingbox")
                                        .font(.caption).foregroundStyle(PopTheme.mint)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) { deleting = car } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .popScreen()
            .navigationTitle("Hot Wheels")
            .searchable(text: $query, prompt: "Model, Series, Variant, or Location")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Collections", systemImage: "chevron.left", action: onCollections)
                }
            }
            .sheet(isPresented: $adding) { CarEditor() }
            .sheet(item: $editing) { CarEditor(car: $0) }
            .confirmationDialog("Delete This Car?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { car in
                Button("Delete Car", role: .destructive) {
                    context.delete(car)
                    do { try context.save() } catch {
                        context.rollback()
                        self.error = error.localizedDescription
                    }
                }
            }
        }
    }
}

private struct CarDraft {
    var name = ""
    var series = ""
    var variant = ""
    var box = ""
    var compartment = ""
    var photoData: Data?

    static let examples: [Self] = [
        .init(name: "Nissan Skyline GT-R (BNR34)", series: "HW J-Imports", variant: "Blue", box: "HW-01", compartment: "B2"),
        .init(name: "Porsche 911 GT3", series: "HW Exotics", variant: "Yellow", box: "HW-01", compartment: "A1"),
        .init(name: "’69 Dodge Charger", series: "Muscle Mania", variant: "Orange", box: "HW-01", compartment: "A2")
    ]

    mutating func trimFields() {
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        series = series.trimmingCharacters(in: .whitespacesAndNewlines)
        variant = variant.trimmingCharacters(in: .whitespacesAndNewlines)
        box = box.trimmingCharacters(in: .whitespacesAndNewlines)
        compartment = compartment.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct CarEditor: View {
    private let car: DieCastCar?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CarDraft
    @State private var showingCamera = false
    @State private var showingSamples = false
    @State private var analyzing = false
    @State private var error: String?

    init(car: DieCastCar? = nil) {
        self.car = car
        _draft = State(initialValue: .init(name: car?.name ?? "", series: car?.series ?? "",
                                           variant: car?.variant ?? "", box: car?.box ?? "",
                                           compartment: car?.compartment ?? "", photoData: car?.photoData))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Package Photo") {
                    if let data = draft.photoData, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
                    }
                    Button(draft.photoData == nil ? "Scan Package" : "Retake Photo", systemImage: "camera") {
                        Task { await openCamera() }
                    }
                    if car == nil {
                        Button("Use a Sample Package", systemImage: "photo") { showingSamples = true }
                    }
                    if analyzing { ProgressView("Reading package…") }
                }
                Section("Car Details") {
                    TextField("Model", text: $draft.name)
                    TextField("Series", text: $draft.series)
                    TextField("Color or Variant", text: $draft.variant)
                }
                Section("Storage Location") {
                    TextField("Box", text: $draft.box)
                    TextField("Compartment", text: $draft.compartment)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .popScreen()
            .navigationTitle(car == nil ? "Add Hot Wheels Car" : "Edit Hot Wheels Car")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Car", action: save)
                        .disabled(analyzing || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Choose a Sample Package", isPresented: $showingSamples, titleVisibility: .visible) {
                ForEach(CarDraft.examples.indices, id: \.self) { index in
                    Button(CarDraft.examples[index].name) { draft = CarDraft.examples[index]; error = nil }
                }
            }
            .sheet(isPresented: $showingCamera) {
                HotWheelsPackageCamera { data in
                    draft.photoData = data
                    analyzing = true
                    Task { await recognize(data) }
                }
            }
        }
    }

    @MainActor private func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = "The camera is unavailable. You can enter the car details or choose a sample."
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed: Bool
        if status == .notDetermined {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            allowed = status == .authorized
        }
        if allowed {
            error = nil
            showingCamera = true
        } else {
            error = "Allow camera access in Settings to scan Hot Wheels packages."
        }
    }

    @MainActor private func recognize(_ data: Data) async {
        defer { analyzing = false }
        do {
            let suggestions = try await Task.detached { try CarPackageRecognition.read(data) }.value
            if let name = suggestions.name, draft.name.isEmpty { draft.name = name }
            if let series = suggestions.series, draft.series.isEmpty { draft.series = series }
            if suggestions.name == nil && suggestions.series == nil {
                error = "No model or series was read. Enter the details from the package."
            }
        } catch {
            self.error = "Couldn't read the package. Your photo is saved with the draft."
        }
    }

    private func save() {
        draft.trimFields()
        guard !draft.name.isEmpty else { return }
        if let car {
            car.name = draft.name
            car.series = draft.series
            car.variant = draft.variant
            car.box = draft.box
            car.compartment = draft.compartment
            car.photoData = draft.photoData
        } else {
            context.insert(DieCastCar(name: draft.name, series: draft.series, variant: draft.variant,
                                      box: draft.box, compartment: draft.compartment, photoData: draft.photoData))
        }
        do { try context.save(); dismiss() } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

private struct HotWheelsPackageCamera: View {
    let onCapture: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var request = 0
    @State private var guide: CGRect?
    @State private var photo: UIImage?
    @State private var takingPhoto = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack {
                GeometryReader { geometry in
                    let initial = CameraFraming.normalizedGuide(in: geometry.size, aspectRatio: 0.63)
                    let selection = guide ?? initial
                    let frame = CameraFraming.guide(in: geometry.size, normalized: selection)
                    ZStack {
                        Color.black
                        if let photo {
                            Image(uiImage: photo).resizable().scaledToFit()
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                        } else {
                            FrontPhotoCamera(request: request, normalizedGuide: selection, onImage: {
                                photo = $0
                                takingPhoto = false
                            }, onError: {
                                takingPhoto = false
                                error = "Couldn't take the photo. Try again."
                            })
                            CameraGuide(viewport: geometry.size, normalizedGuide: $guide, initialGuide: initial)
                                .allowsHitTesting(!takingPhoto)
                        }
                    }
                    .clipped()
                }
                if let photo {
                    HStack {
                        Button("Retake") { self.photo = nil; error = nil }
                        Spacer()
                        Button("Use Photo") { usePhoto(photo) }.buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    Button("Take Photo", systemImage: "camera.fill") {
                        error = nil
                        takingPhoto = true
                        request += 1
                    }
                    .buttonStyle(PopButtonStyle())
                    .disabled(takingPhoto)
                    .padding()
                }
                if let error { Text(error).foregroundStyle(.red).padding(.horizontal) }
            }
            .popScreen()
            .navigationTitle("Scan Hot Wheels Package")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }

    private func usePhoto(_ photo: UIImage) {
        let scale = min(1, 2000 / max(photo.size.width, photo.size.height))
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            photo.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else {
            error = "Couldn't prepare the photo. Try again."
            return
        }
        onCapture(data)
        dismiss()
    }
}

private enum CarPackageRecognition {
    static func read(_ data: Data) throws -> (name: String?, series: String?) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(data: data).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> (String, CGRect)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return text.isEmpty ? nil : (text, observation.boundingBox)
        }
        let series = lines.first { text, _ in
            text.range(of: #"^HW\s+[\p{L}\p{N}]|\b(?:MUSCLE MANIA|THEN AND NOW|BAJA BLAZERS|FACTORY FRESH|ROD SQUAD|TOONED)\b"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
        }?.0
        let name = lines.filter { text, bounds in
            bounds.midY < 0.32 && text != series && (3...70).contains(text.count) &&
                text.rangeOfCharacter(from: .letters) != nil &&
                text.range(of: #"\b(?:HOT\s*WHEELS|MATTEL|WARNING|CHOKING HAZARD|MADE IN|WWW|SMALL PARTS|AGES|NOT FOR CHILDREN)\b"#,
                           options: [.regularExpression, .caseInsensitive]) == nil
        }.max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?.0
        return (name, series)
    }
}
