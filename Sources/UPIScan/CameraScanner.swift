import AVFoundation
import SwiftUI
import UIKit

/// Cameras offered in the app. The main 1× camera is left out on purpose:
/// it's faulty on this iPhone.
enum Lens: String, CaseIterable, Identifiable {
    case ultraWide, tele
    var id: String { rawValue }

    var label: String {
        switch self {
        case .ultraWide: "0.5×"
        case .tele: "Tele"
        }
    }

    var name: String {
        switch self {
        case .ultraWide: "ultra-wide (0.5×)"
        case .tele: "telephoto"
        }
    }

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultraWide: .builtInUltraWideCamera
        case .tele: .builtInTelephotoCamera
        }
    }

    var isAvailable: Bool {
        AVCaptureDevice.default(deviceType, for: .video, position: .back) != nil
    }
}

/// What the chosen camera is doing right now.
enum CameraHealth: Equatable {
    case starting
    case ok
    case noPicture
    case black
    case failed(String)

    var isProblem: Bool {
        switch self {
        case .noPicture, .black, .failed: true
        default: false
        }
    }
}

/// Live camera preview that reads QR codes from one physical lens, and checks
/// that the lens is actually sending a picture.
struct CameraScanner: UIViewControllerRepresentable {
    var lens: Lens
    var torch: Bool
    var isActive: Bool
    var onCode: (String) -> Void
    var onHealth: (CameraHealth) -> Void
    var onZoom: (CGFloat) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.onCode = onCode
        vc.onHealth = onHealth
        vc.onZoom = onZoom
        return vc
    }

    func updateUIViewController(_ vc: ScannerController, context: Context) {
        vc.onCode = onCode
        vc.onHealth = onHealth
        vc.onZoom = onZoom
        vc.apply(lens: lens, torch: torch, active: isActive)
    }

    static func dismantleUIViewController(_ vc: ScannerController, coordinator: ()) {
        vc.shutdown()
    }
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onHealth: ((CameraHealth) -> Void)?
    var onZoom: ((CGFloat) -> Void)?

    /// Auto-zoom: if no QR is found, step through these every 2 seconds, then start over.
    private let zoomSteps: [CGFloat] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
    private let zoomInterval: TimeInterval = 2
    private var zoomIndex = 0
    private var lastZoomChange = Date()

    private let session = AVCaptureSession()
    private let metadataOutput = AVCaptureMetadataOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let frameMonitor = FrameMonitor()
    private let queue = DispatchQueue(label: "upiscan.camera")
    private let frameQueue = DispatchQueue(label: "upiscan.frames")
    private var preview: AVCaptureVideoPreviewLayer?
    private var input: AVCaptureDeviceInput?
    private var currentLens: Lens?
    private var active = false
    private var torchOn = false
    private var lastCode: String?
    private var lastCodeTime = Date.distantPast

    // Health tracking
    private var checkStart = Date()
    private var lastFrame = Date.distantPast
    private var darkSince: Date?
    private var health: CameraHealth = .starting
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer

        frameMonitor.onBrightness = { [weak self] value in
            Task { @MainActor in self?.gotFrame(brightness: value) }
        }
        observeSession()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHealth() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    func shutdown() {
        timer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
        nonisolated(unsafe) let session = self.session
        queue.async { session.stopRunning() }
    }

    func apply(lens: Lens, torch: Bool, active newActive: Bool) {
        if lens != currentLens { switchTo(lens) }
        if torch != torchOn, let device = input?.device, device.hasTorch, device.isTorchAvailable,
           (try? device.lockForConfiguration()) != nil {
            device.torchMode = torch ? .on : .off
            device.unlockForConfiguration()
            torchOn = torch
        }
        if newActive != active {
            active = newActive
            if active {
                lastCode = nil
                resetHealth()   // also resets zoom to 1× for the next scan
            }
            nonisolated(unsafe) let session = self.session
            queue.async { newActive ? session.startRunning() : session.stopRunning() }
        }
    }

    private func switchTo(_ lens: Lens) {
        currentLens = lens
        torchOn = false
        resetHealth()
        guard let device = AVCaptureDevice.default(lens.deviceType, for: .video, position: .back) else {
            report(.failed("This iPhone has no \(lens.name) camera."))
            return
        }
        do {
            let newInput = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            if let input { session.removeInput(input) }
            input = nil
            guard session.canAddInput(newInput) else {
                session.commitConfiguration()
                report(.failed("iOS wouldn't connect the \(lens.name) camera."))
                return
            }
            session.addInput(newInput)
            input = newInput

            // Outputs can only be configured once a camera input is connected.
            if !session.outputs.contains(metadataOutput), session.canAddOutput(metadataOutput) {
                session.addOutput(metadataOutput)
                metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
            }
            if !session.outputs.contains(videoOutput), session.canAddOutput(videoOutput) {
                videoOutput.alwaysDiscardsLateVideoFrames = true
                videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                ]
                videoOutput.setSampleBufferDelegate(frameMonitor, queue: frameQueue)
                session.addOutput(videoOutput)
            }
            session.commitConfiguration()

            if metadataOutput.availableMetadataObjectTypes.contains(.qr) {
                metadataOutput.metadataObjectTypes = [.qr]
            }

            try device.lockForConfiguration()
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .near
            }
            device.unlockForConfiguration()
        } catch {
            report(.failed("Couldn't open the \(lens.name) camera: \(error.localizedDescription)"))
        }
    }

    // MARK: - Health

    private func resetHealth() {
        checkStart = Date()
        lastFrame = .distantPast
        darkSince = nil
        report(.starting)
        setZoom(index: 0, animated: false)
    }

    // MARK: - Auto-zoom

    private func stepZoomIfIdle() {
        guard active, health == .ok, Date().timeIntervalSince(lastZoomChange) >= zoomInterval - 0.1 else { return }
        setZoom(index: (zoomIndex + 1) % zoomSteps.count, animated: true)
    }

    private func setZoom(index: Int, animated: Bool) {
        zoomIndex = index
        lastZoomChange = Date()
        guard let device = input?.device, (try? device.lockForConfiguration()) != nil else { return }
        let maxZoom = min(device.activeFormat.videoMaxZoomFactor, zoomSteps.last ?? 3)
        let target = max(device.minAvailableVideoZoomFactor, min(zoomSteps[index], maxZoom))
        if animated {
            device.ramp(toVideoZoomFactor: target, withRate: 8)
        } else {
            device.cancelVideoZoomRamp()
            device.videoZoomFactor = target
        }
        device.unlockForConfiguration()
        onZoom?(target)
    }

    private func gotFrame(brightness: Double) {
        guard active else { return }
        lastFrame = Date()
        if brightness < 4 && !torchOn {
            if darkSince == nil { darkSince = Date() }
        } else {
            darkSince = nil
        }
        if case .failed = health { return }
        if darkSince == nil { report(.ok) }
    }

    private func checkHealth() {
        guard active, input != nil else { return }
        if case .failed = health { return }
        let now = Date()
        if now.timeIntervalSince(checkStart) > 4, lastFrame < checkStart {
            report(.noPicture)
        } else if now.timeIntervalSince(lastFrame) > 4, lastFrame > checkStart {
            report(.noPicture)
        } else if let darkSince, now.timeIntervalSince(darkSince) > 3 {
            report(.black)
        }
        stepZoomIfIdle()
    }

    private func report(_ new: CameraHealth) {
        guard new != health else { return }
        health = new
        onHealth?(new)
    }

    private func observeSession() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] note in
            let err = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            let msg = "Camera error \(err?.code ?? 0): \(err?.localizedDescription ?? "unknown")"
            MainActor.assumeIsolated { self?.report(.failed(msg)) }
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] note in
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue ?? -1
            let reason: String
            switch AVCaptureSession.InterruptionReason(rawValue: raw) {
            case .videoDeviceInUseByAnotherClient: reason = "Another app is using the camera."
            case .videoDeviceNotAvailableDueToSystemPressure: reason = "Camera paused because the phone is too hot or busy."
            case .videoDeviceNotAvailableWithMultipleForegroundApps: reason = "Camera isn't available in split view."
            case .videoDeviceNotAvailableInBackground: reason = "Camera paused in the background."
            default: reason = "Camera was interrupted (reason \(raw))."
            }
            MainActor.assumeIsolated { self?.report(.failed(reason)) }
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.health = .starting
                self?.resetHealth()
            }
        })
    }

    // MARK: - QR codes

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput objects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        MainActor.assumeIsolated {
            guard active else { return }
            if code == lastCode, Date().timeIntervalSince(lastCodeTime) < 2 { return }
            lastCode = code
            lastCodeTime = Date()
            onCode?(code)
        }
    }
}

/// Samples the camera picture a couple of times a second and reports its
/// average brightness (0–255), so a dead or black lens can be detected.
final class FrameMonitor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onBrightness: (@Sendable (Double) -> Void)?
    private var last = Date.distantPast

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(last) > 0.4,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = now

        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return }
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        guard width > 0, height > 0 else { return }
        let luma = base.assumingMemoryBound(to: UInt8.self)

        var sum = 0, count = 0
        for y in stride(from: 0, to: height, by: max(1, height / 32)) {
            for x in stride(from: 0, to: width, by: max(1, width / 32)) {
                sum += Int(luma[y * rowBytes + x])
                count += 1
            }
        }
        onBrightness?(Double(sum) / Double(max(count, 1)))
    }
}

/// Reads a QR code from a still photo (for the gallery option).
enum QRImageReader {
    static func read(_ data: Data) -> String? {
        guard let image = CIImage(data: data),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        else { return nil }
        let features = detector.features(in: image).compactMap { $0 as? CIQRCodeFeature }
        return features.first?.messageString
    }
}
