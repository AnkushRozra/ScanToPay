import AVFoundation
import SwiftUI

/// Full-screen flashlight. Turns the flash on through the ultra-wide (0.5×)
/// camera, because the Control Center flashlight goes through the broken 1×
/// camera on this iPhone.
struct FlashlightView: View {
    var onClose: () -> Void

    @State private var isOn = false
    @State private var level: Float = 1.0
    @State private var error: String?
    @Environment(\.scenePhase) private var scenePhase

    private let levels: [(String, Float)] = [("Low", 0.25), ("Medium", 0.6), ("High", 1.0)]

    var body: some View {
        ZStack {
            (isOn ? Color.white.opacity(0.12) : Color.black).ignoresSafeArea()
            RadialGradient(colors: [isOn ? Palette.lilac.opacity(0.55) : .clear, .clear],
                           center: .center, startRadius: 10, endRadius: 320)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.3), value: isOn)

            VStack(spacing: 28) {
                HStack {
                    Spacer()
                    Button("Done") { Task { await Torch.shared.set(on: false, level: level) }; onClose() }
                        .font(.headline)
                }

                Spacer()

                Button { toggle() } label: {
                    Image(systemName: isOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.system(size: 72, weight: .semibold))
                        .foregroundStyle(isOn ? Palette.deep : .white)
                        .frame(width: 180, height: 180)
                        .background(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.12)), in: Circle())
                        .shadow(color: isOn ? Palette.lilac : .clear, radius: 40)
                        .scaleEffect(isOn ? 1.05 : 1)
                        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: isOn)
                }
                .sensoryFeedback(.impact, trigger: isOn)

                Text(isOn ? "Flashlight on" : "Tap to turn on")
                    .font(.title3.bold())

                HStack(spacing: 10) {
                    ForEach(levels, id: \.0) { name, value in
                        Button(name) {
                            level = value
                            if isOn { apply(true) }
                        }
                        .font(.subheadline.bold())
                        .frame(width: 88, height: 40)
                        .background(level == value ? AnyShapeStyle(Palette.purple) : AnyShapeStyle(.white.opacity(0.12)),
                                    in: Capsule())
                    }
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }

                Spacer()

                Text("Keep UPI Scan open while you use it. iOS may switch the flash off if you leave the app.")
                    .font(.caption).foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .foregroundStyle(.white)
        }
        .task {
            // Wait for the scanner to release the camera, then switch on.
            try? await Task.sleep(for: .milliseconds(600))
            apply(true)
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app: switch the flash back on if it was on.
            if phase == .active, isOn { apply(true) }
        }
        .onDisappear { Task { await Torch.shared.set(on: false, level: level) } }
    }

    private func toggle() { apply(!isOn) }

    private func apply(_ on: Bool) {
        Task {
            if let problem = await Torch.shared.set(on: on, level: level) {
                error = problem
                isOn = false
            } else {
                error = nil
                isOn = on
            }
        }
    }
}

/// Switches the flash through a working camera (ultra-wide first, then telephoto).
/// On this iPhone the flash only lights while that camera is actually running, so
/// a small capture session is started for it (its frames are thrown away).
final class Torch: @unchecked Sendable {
    static let shared = Torch()

    private let queue = DispatchQueue(label: "upiscan.torch")
    private let session = AVCaptureSession()
    private var device: AVCaptureDevice?
    private var configured = false

    /// Returns an error message, or nil if it worked.
    @discardableResult
    func set(on: Bool, level: Float) async -> String? {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.apply(on: on, level: level)) }
        }
    }

    private func configure() -> String? {
        if configured { return nil }
        let types: [AVCaptureDevice.DeviceType] = [.builtInUltraWideCamera, .builtInTelephotoCamera]
        guard let device = types.lazy
            .compactMap({ AVCaptureDevice.default($0, for: .video, position: .back) })
            .first(where: \.hasTorch)
        else { return "No camera with a flash could be used." }
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            return "Couldn't open the \(device.localizedName). Check camera access in Settings."
        }
        session.beginConfiguration()
        session.sessionPreset = .low
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return "The camera is busy. Close other camera apps and try again."
        }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        self.device = device
        configured = true
        return nil
    }

    private func apply(on: Bool, level: Float) -> String? {
        if !on {
            if let device, (try? device.lockForConfiguration()) != nil {
                if device.torchMode != .off { device.torchMode = .off }
                device.unlockForConfiguration()
            }
            if session.isRunning { session.stopRunning() }
            return nil
        }
        if let problem = configure() { return problem }
        guard let device else { return "No camera with a flash could be used." }
        if !session.isRunning { session.startRunning() }
        // The flash becomes available a moment after the camera starts.
        for _ in 0..<20 where !device.isTorchAvailable { Thread.sleep(forTimeInterval: 0.1) }
        guard device.isTorchAvailable else {
            return "The flash isn't available right now. It may be too hot, or another app is using the camera."
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            try device.setTorchModeOn(level: max(0.05, min(level, AVCaptureDevice.maxAvailableTorchLevel)))
            return nil
        } catch {
            return "Couldn't switch the flash: \(error.localizedDescription)"
        }
    }
}
