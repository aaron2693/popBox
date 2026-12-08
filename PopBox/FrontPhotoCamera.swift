import AVFoundation
import CoreImage
import SwiftUI
import UIKit

enum CameraFraming {
    static func normalizedGuide(in viewport: CGSize, aspectRatio: CGFloat) -> CGRect? {
        guard viewport.width > 0, viewport.height > 0 else { return nil }
        let guide = guide(in: viewport, aspectRatio: aspectRatio)
        return CGRect(x: guide.minX / viewport.width, y: guide.minY / viewport.height,
                      width: guide.width / viewport.width, height: guide.height / viewport.height)
    }

    private static func guide(in viewport: CGSize, aspectRatio: CGFloat = 0.72) -> CGRect {
        let height = min(viewport.height * 0.72, viewport.width * 0.88 / aspectRatio)
        let width = height * aspectRatio
        return CGRect(x: (viewport.width - width) / 2, y: (viewport.height - height) / 2,
                      width: width, height: height)
    }

    static func guide(in viewport: CGSize, normalized: CGRect?) -> CGRect {
        guard let normalized else { return guide(in: viewport) }
        return CGRect(x: normalized.minX * viewport.width, y: normalized.minY * viewport.height,
                      width: normalized.width * viewport.width, height: normalized.height * viewport.height)
    }

    /// Map the guide through the same centered aspect-fill transform used by the preview.
    static func crop(in extent: CGRect, viewport: CGSize, guide: CGRect) -> CGRect {
        guard viewport.width > 0, viewport.height > 0, extent.width > 0, extent.height > 0 else { return .null }
        let scale = max(viewport.width / extent.width, viewport.height / extent.height)
        let marginX = (extent.width * scale - viewport.width) / 2
        let marginY = (extent.height * scale - viewport.height) / 2
        // SwiftUI starts at the top; Core Image starts at the bottom.
        let rect = CGRect(x: extent.minX + (guide.minX + marginX) / scale,
                          y: extent.maxY - (guide.maxY + marginY) / scale,
                          width: guide.width / scale, height: guide.height / scale)
        return rect.integral.intersection(extent)
    }
}

struct CameraGuide: View {
    let viewport: CGSize
    @Binding var normalizedGuide: CGRect?
    var initialGuide: CGRect? = nil
    var minimumSide: CGFloat = 100
    @State private var dragStart: CGRect?
    @State private var showHint = true
    private let handlePositions: [UnitPoint] = [
        .topLeading, .top, .topTrailing, .leading, .trailing,
        .bottomLeading, .bottom, .bottomTrailing
    ]

    var body: some View {
        let guide = CameraFraming.guide(in: viewport, normalized: normalizedGuide ?? initialGuide)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(PopTheme.mint, lineWidth: 3)
                .frame(width: guide.width, height: guide.height)
                .position(x: guide.midX, y: guide.midY)
                .allowsHitTesting(false)
            ForEach(handlePositions.indices, id: \.self) { index in
                let handle = handlePositions[index]
                Circle()
                    .fill(PopTheme.mint)
                    .frame(width: 12, height: 12)
                    .frame(width: min(44, guide.width / 2), height: min(44, guide.height / 2))
                    .contentShape(Rectangle())
                    .position(x: guide.minX + guide.width * handle.x,
                              y: guide.minY + guide.height * handle.y)
                    .gesture(dragGesture(from: guide, handle: handle))
            }
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 28, height: 28)
                .background(PopTheme.mint, in: Circle())
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
                .position(x: min(max(guide.midX, 22), viewport.width - 22),
                          y: guide.minY >= 46 ? guide.minY - 24 : guide.minY + 24)
                .gesture(dragGesture(from: guide))
        }
        .frame(width: viewport.width, height: viewport.height)
        .coordinateSpace(name: "cameraGuide")
        .accessibilityHidden(true)
        .overlay(alignment: .top) {
            if showHint {
                Text("Drag the arrow icon to move the frame. Drag the sides or corners to resize it.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            withAnimation(.easeOut) { showHint = false }
        }
    }

    private func dragGesture(from guide: CGRect, handle: UnitPoint? = nil) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("cameraGuide"))
            .onChanged { value in
                guard viewport.width > 0, viewport.height > 0 else { return }
                let start = dragStart ?? guide
                dragStart = start
                if let handle {
                    resize(start, at: handle, by: value.translation)
                } else {
                    let x = min(max(0, start.minX + value.translation.width), max(0, viewport.width - start.width))
                    let y = min(max(0, start.minY + value.translation.height), max(0, viewport.height - start.height))
                    updateGuide(CGRect(x: x, y: y, width: start.width, height: start.height))
                }
            }
            .onEnded { _ in dragStart = nil }
    }

    private func resize(_ start: CGRect, at handle: UnitPoint, by offset: CGSize) {
        let minWidth = min(minimumSide, start.width)
        let minHeight = min(minimumSide, start.height)
        var left = start.minX
        var right = start.maxX
        var top = start.minY
        var bottom = start.maxY
        if handle.x == 0 { left = max(0, min(right - minWidth, left + offset.width)) }
        if handle.x == 1 { right = min(viewport.width, max(left + minWidth, right + offset.width)) }
        if handle.y == 0 { top = max(0, min(bottom - minHeight, top + offset.height)) }
        if handle.y == 1 { bottom = min(viewport.height, max(top + minHeight, bottom + offset.height)) }
        updateGuide(CGRect(x: left, y: top, width: right - left, height: bottom - top))
    }

    private func updateGuide(_ rect: CGRect) {
        normalizedGuide = CGRect(x: rect.minX / viewport.width, y: rect.minY / viewport.height,
                                 width: rect.width / viewport.width, height: rect.height / viewport.height)
    }
}

struct FrontPhotoCamera: UIViewControllerRepresentable {
    let request: Int
    let normalizedGuide: CGRect?
    var onImage: (UIImage) -> Void
    var onError: () -> Void

    func makeUIViewController(context: Context) -> CameraViewController {
        CameraViewController(initialRequest: request)
    }

    func updateUIViewController(_ controller: CameraViewController, context: Context) {
        controller.onImage = onImage
        controller.onError = onError
        controller.capture(request: request, normalizedGuide: normalizedGuide)
    }

    static func dismantleUIViewController(_ controller: CameraViewController, coordinator: ()) {
        controller.stop()
    }
}

final class CameraViewController: UIViewController {
    private let capture = CameraFrameCapture()
    private lazy var preview = AVCaptureVideoPreviewLayer(session: capture.session)
    private var lastRequest: Int
    private var focusIndicator: UIView?
    var onImage: ((UIImage) -> Void)?
    var onError: (() -> Void)?

    init(initialRequest: Int) {
        lastRequest = initialRequest
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(focusAtTap(_:))))
        capture.start { [weak self] started in
            guard let self else { return }
            if started { self.updatePreviewRotation() }
            else { self.onError?() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview.frame = view.bounds
        updatePreviewRotation()
    }

    @objc private func focusAtTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, preview.connection?.isEnabled == true else { return }
        let point = gesture.location(in: view)
        let cameraPoint = preview.captureDevicePointConverted(fromLayerPoint: point)
        capture.focus(at: cameraPoint)

        focusIndicator?.removeFromSuperview()
        let indicator = UIView(frame: CGRect(x: 0, y: 0, width: 58, height: 58))
        indicator.center = point
        indicator.isUserInteractionEnabled = false
        indicator.layer.borderWidth = 2
        indicator.layer.borderColor = UIColor.systemYellow.cgColor
        indicator.layer.cornerRadius = 8
        view.addSubview(indicator)
        focusIndicator = indicator
        UIView.animate(withDuration: 0.25, delay: 0.65, options: [.beginFromCurrentState]) {
            indicator.alpha = 0
        } completion: { _ in
            indicator.removeFromSuperview()
        }
    }

    private func updatePreviewRotation() {
        if let connection = preview.connection, connection.isVideoRotationAngleSupported(rotationAngle) {
            connection.videoRotationAngle = rotationAngle
        }
    }

    private var rotationAngle: CGFloat {
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: return 0
        case .landscapeRight: return 180
        case .portraitUpsideDown: return 270
        default: return 90
        }
    }

    func capture(request: Int, normalizedGuide: CGRect?) {
        guard request != lastRequest else { return }
        lastRequest = request
        guard viewIfLoaded?.window != nil else { return }
        let angle = rotationAngle
        updatePreviewRotation()
        let viewport = view.bounds.size
        let guide = CameraFraming.guide(in: viewport, normalized: normalizedGuide)
        capture.takeFrame(viewport: viewport, guide: guide, angle: angle) { [weak self] image in
            guard let self, self.viewIfLoaded?.window != nil else { return }
            if let image { self.onImage?(UIImage(cgImage: image)) }
            else { self.onError?() }
        }
    }

    func stop() { capture.stop() }
}

/// Session configuration and frame delivery share a serial queue.
private final class CameraFrameCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.popbox.front-camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private let imageContext = CIContext()
    private var cameraDevice: AVCaptureDevice?
    private var focusRequestedAt: TimeInterval?
    private var pending: (id: UUID, viewport: CGSize, guide: CGRect, completion: (CGImage?) -> Void)?

    func start(completion: @escaping (Bool) -> Void) {
        queue.async {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input), self.session.canAddOutput(self.output) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(.hd4K3840x2160) {
                self.session.sessionPreset = .hd4K3840x2160
            } else {
                self.session.sessionPreset = .high
            }
            self.session.addInput(input)
            self.cameraDevice = device
            self.session.addOutput(self.output)
            self.output.alwaysDiscardsLateVideoFrames = true
            self.output.setSampleBufferDelegate(self, queue: self.queue)
            if let connection = self.output.connection(with: .video), connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .off
            }
            self.session.commitConfiguration()
            self.session.startRunning()
            let running = self.session.isRunning
            DispatchQueue.main.async { completion(running) }
        }
    }

    func focus(at point: CGPoint) {
        queue.async {
            guard self.session.isRunning, let device = self.cameraDevice,
                  (0...1).contains(point.x), (0...1).contains(point.y) else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .continuousAutoFocus
                    self.focusRequestedAt = ProcessInfo.processInfo.systemUptime
                } else if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                    self.focusRequestedAt = ProcessInfo.processInfo.systemUptime
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .continuousAutoExposure
                }
            } catch {
                // Leave the device's current automatic settings in place.
            }
        }
    }

    func takeFrame(viewport: CGSize, guide: CGRect, angle: CGFloat, completion: @escaping (CGImage?) -> Void) {
        queue.async {
            guard self.pending == nil else { return }
            guard self.session.isRunning, let connection = self.output.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            if connection.videoRotationAngle != angle { connection.videoRotationAngle = angle }
            let id = UUID()
            self.pending = (id, viewport, guide, completion)
            self.queue.asyncAfter(deadline: .now() + 3) {
                guard self.pending?.id == id else { return }
                self.pending = nil
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pending, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        if let focusRequestedAt {
            let elapsed = ProcessInfo.processInfo.systemUptime - focusRequestedAt
            if elapsed < 0.15 || (elapsed < 0.7 && cameraDevice?.isAdjustingFocus == true) { return }
        }
        let image = CIImage(cvPixelBuffer: buffer)
        // A frame queued during an orientation change can still have the old dimensions.
        guard (connection.videoRotationAngle == 90 || connection.videoRotationAngle == 270)
                == (image.extent.height > image.extent.width) else { return }
        self.pending = nil
        let rect = CameraFraming.crop(in: image.extent, viewport: pending.viewport, guide: pending.guide)
        let cropped = rect.isNull || rect.isEmpty ? nil : imageContext.createCGImage(image, from: rect)
        DispatchQueue.main.async { pending.completion(cropped) }
    }

    func stop() {
        queue.async {
            self.pending = nil
            self.output.setSampleBufferDelegate(nil, queue: nil)
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}

struct FramedPhotoCapture: View {
    let title: String
    let aspectRatio: CGFloat
    var minimumSide: CGFloat = 100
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
                    let initial = CameraFraming.normalizedGuide(in: geometry.size, aspectRatio: aspectRatio)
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
                            CameraGuide(viewport: geometry.size, normalizedGuide: $guide, initialGuide: initial, minimumSide: minimumSide)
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
            .navigationTitle(title)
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
