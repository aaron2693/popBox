import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

struct AddSeriesLogoView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var series = ""
    @State private var picker: PhotosPickerItem?
    @State private var source: Data?
    @State private var photo: Data?
    @State private var cropping = false
    @State private var takingPhoto = false
    @State private var error: String?

    private var name: String { series.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Series Name", text: $series)
                Section("Logo Photo") {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                    }
                    PhotosPicker(selection: $picker, matching: .images) {
                        Label("Choose from Photos", systemImage: "photo")
                    }
                    Button("Take Photo", systemImage: "camera") { Task { await openCamera() } }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .popScreen()
            .navigationTitle("Add Logo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(SeriesLogo.sagaIdentity(name).isEmpty || photo == nil)
                }
            }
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
                if let source { LogoCropEditor(data: source) { photo = $0 } }
            }
            .sheet(isPresented: $takingPhoto) {
                FramedPhotoCapture(title: "Photograph a Logo", aspectRatio: 1.35, minimumSide: 24) { photo = $0 }
            }
        }
    }

    @MainActor private func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = "Camera unavailable. Choose a logo image from Photos."
            return
        }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed = permission == .notDetermined
            ? await AVCaptureDevice.requestAccess(for: .video)
            : permission == .authorized
        if allowed {
            error = nil
            takingPhoto = true
        } else {
            error = "Allow camera access in Settings to photograph a logo."
        }
    }

    private func save() {
        guard let photo, !SeriesLogo.sagaIdentity(name).isEmpty else { return }
        let logo = SavedSeriesLogo(series: name, imageData: photo)
        context.insert(logo)
        do {
            try context.save()
            dismiss()
        } catch {
            context.delete(logo)
            self.error = "Couldn't save the logo. " + error.localizedDescription
        }
    }
}
