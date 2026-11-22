import AVFoundation
import CoreImage
import SwiftUI
import UIKit

enum CameraFraming {
    static func guide(in viewport: CGSize) -> CGRect {
        let height = min(viewport.height * 0.72, viewport.width * 0.88 / 0.72)
        let width = height * 0.72
        return CGRect(x: (viewport.width - width) / 2, y: (viewport.height - height) / 2,
                      width: width, height: height)
    }

    /// Map the guide through the same centered aspect-fill transform used by the preview.
    static func crop(in extent: CGRect, viewport: CGSize) -> CGRect {
        guard viewport.width > 0, viewport.height > 0, extent.width > 0, extent.height > 0 else { return .null }
        let scale = max(viewport.width / extent.width, viewport.height / extent.height)
        let guide = guide(in: viewport)
        let marginX = (extent.width * scale - viewport.width) / 2
        let marginY = (extent.height * scale - viewport.height) / 2
        // SwiftUI starts at the top; Core Image starts at the bottom.
        let rect = CGRect(x: extent.minX + (guide.minX + marginX) / scale,
                          y: extent.maxY - (guide.maxY + marginY) / scale,
                          width: guide.width / scale, height: guide.height / scale)
        return rect.integral.intersection(extent)
    }
}

struct FrontPhotoCamera: UIViewControllerRepresentable {
    let request: Int
    var onImage: (UIImage) -> Void
    var onError: () -> Void

    func makeUIViewController(context: Context) -> CameraViewController {
        CameraViewController(initialRequest: request)
    }

    func updateUIViewController(_ controller: CameraViewController, context: Context) {
        controller.onImage = onImage
        controller.onError = onError
        controller.capture(request: request)
    }

    static func dismantleUIViewController(_ controller: CameraViewController, coordinator: ()) {
        controller.stop()
    }
}

final class CameraViewController: UIViewController {
    private let capture = CameraFrameCapture()
    private lazy var preview = AVCaptureVideoPreviewLayer(session: capture.session)
    private var lastRequest: Int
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

    func capture(request: Int) {
        guard request != lastRequest else { return }
        lastRequest = request
        guard viewIfLoaded?.window != nil else { return }
        let angle = rotationAngle
        updatePreviewRotation()
        capture.takeFrame(viewport: view.bounds.size, angle: angle) { [weak self] image in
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
    private var pending: (id: UUID, viewport: CGSize, completion: (CGImage?) -> Void)?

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

    func takeFrame(viewport: CGSize, angle: CGFloat, completion: @escaping (CGImage?) -> Void) {
        queue.async {
            guard self.pending == nil else { return }
            guard self.session.isRunning, let connection = self.output.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            if connection.videoRotationAngle != angle { connection.videoRotationAngle = angle }
            let id = UUID()
            self.pending = (id, viewport, completion)
            self.queue.asyncAfter(deadline: .now() + 3) {
                guard self.pending?.id == id else { return }
                self.pending = nil
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pending, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        // A frame queued during an orientation change can still have the old dimensions.
        guard (connection.videoRotationAngle == 90 || connection.videoRotationAngle == 270)
                == (image.extent.height > image.extent.width) else { return }
        self.pending = nil
        let rect = CameraFraming.crop(in: image.extent, viewport: pending.viewport)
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
