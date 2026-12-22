import AVFoundation
import UIKit

/// The camera over AVFoundation, and not VisionKit's scanner, which iPads with an A10 that run iOS 18 do not have.
@MainActor
final class DeviceCamera: CodeCamera {
    var onCode: ((String) -> Void)?
    var onRunning: ((Bool) -> Void)?
    private(set) var preview: UIView?

    private var capture: Capture?

    func access() async -> CameraAccess {
        guard AVCaptureDevice.default(for: .video) != nil else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .allowed
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        case .denied: return .denied
        // By Screen Time or the device's manager: not the player's to allow
        default: return .unavailable
        }
    }

    func start() async -> Bool {
        let capture = Capture(
            onCode: { [weak self] text in Task { @MainActor in self?.onCode?(text) } },
            onRunning: { [weak self] running in Task { @MainActor in self?.onRunning?(running) } })
        self.capture = capture
        guard await capture.start() else { return false }
        preview = PreviewView(session: capture.session)
        return true
    }

    func stop() {
        capture?.stop()
        capture = nil
        preview = nil
    }
}

/// The session, used on its queue alone, as starting and stopping it block; but for the preview's layer, which takes it
/// on the main thread.
private final class Capture: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "org.mudlet.mudlet.scanner")
    private let onCode: @Sendable (String) -> Void
    private let onRunning: @Sendable (Bool) -> Void

    init(onCode: @escaping @Sendable (String) -> Void, onRunning: @escaping @Sendable (Bool) -> Void) {
        self.onCode = onCode
        self.onRunning = onRunning
        super.init()
        let center = NotificationCenter.default
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            center.addObserver(self, selector: #selector(stopped), name: name, object: session)
        }
        center.addObserver(
            self, selector: #selector(resumed), name: AVCaptureSession.interruptionEndedNotification, object: session)
    }

    func start() async -> Bool {
        await withCheckedContinuation { started in
            queue.async {
                guard self.configure() else { return started.resume(returning: false) }
                self.session.startRunning()
                // Taken already: it starts once given back, and onRunning says so
                if self.session.isInterrupted { self.onRunning(false) }
                started.resume(returning: true)
            }
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    private func configure() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return false }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: queue)
        // Only once it is in the session: asked for a type not available, it raises an exception
        guard output.availableMetadataObjectTypes.contains(.qr) else { return false }
        output.metadataObjectTypes = [.qr]
        // Or an iPad gives no camera to an app beside another
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        return true
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection
    ) {
        for case let code as AVMetadataMachineReadableCodeObject in objects {
            if let text = code.stringValue { onCode(text) }
        }
    }

    @objc private func stopped() { onRunning(false) }
    @objc private func resumed() { onRunning(true) }
}

private final class PreviewView: UIView {
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var rotation: NSKeyValueObservation?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    init(session: AVCaptureSession) {
        super.init(frame: .zero)
        guard let layer = layer as? AVCaptureVideoPreviewLayer, let device = AVCaptureDevice.default(for: .video) else {
            return
        }
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        // Else the picture lies on its side in landscape
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
            [weak self] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in self?.turn(to: angle) }
        }
        self.coordinator = coordinator
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func turn(to angle: CGFloat) {
        guard let connection = (layer as? AVCaptureVideoPreviewLayer)?.connection,
            connection.isVideoRotationAngleSupported(angle)
        else { return }
        connection.videoRotationAngle = angle
    }
}
