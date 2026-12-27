import AVFoundation
import PhotosUI
import SwiftUI

struct ScannerView: View {
    @State private var lens: Lens = .ultraWide
    @State private var torch = false
    @State private var health: CameraHealth = .starting
    @State private var zoom: CGFloat = 1
    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var payment: UPIPayment?
    @State private var otherCode: String?
    @State private var message: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var scanPulse = false
    @State private var found = 0
    @State private var showFlashlight = false

    private var scanning: Bool {
        permission == .authorized && payment == nil && otherCode == nil && !showFlashlight
    }

    var body: some View {
        ZStack {
            if permission == .authorized {
                CameraScanner(lens: lens, torch: torch, isActive: scanning,
                              onCode: handle,
                              onHealth: { health = $0 },
                              onZoom: { z in withAnimation(.easeInOut(duration: 0.3)) { zoom = z } })
                    .ignoresSafeArea()
            } else {
                permissionView
            }

            viewfinder
            VStack {
                topBar
                Spacer()
                controls
            }
            .padding()
        }
        .sensoryFeedback(.success, trigger: found)
        .sensoryFeedback(.error, trigger: health.isProblem) { _, isProblem in isProblem }
        .task { await askCamera() }
        // upiscan://flashlight — opened by the Control Center / Lock Screen button.
        .onOpenURL { url in
            guard url.scheme == "upiscan" else { return }
            payment = nil
            otherCode = nil
            torch = false
            showFlashlight = (url.host == "flashlight")   // upiscan://scan → back to scanner
        }
        .fullScreenCover(isPresented: $showFlashlight) {
            FlashlightView { showFlashlight = false }
        }
        .sheet(item: Binding(get: { payment.map(PaymentBox.init) }, set: { if $0 == nil { payment = nil } })) { box in
            PaymentSheet(payment: box.payment) { payment = nil }
                .presentationDetents([.large])
        }
        .alert(otherLink != nil ? "Open this link?" : "Not a UPI QR code",
               isPresented: Binding(get: { otherCode != nil }, set: { if !$0 { otherCode = nil } })) {
            if let link = otherLink {
                Button("Yes") {
                    otherCode = nil
                    UIApplication.shared.open(link) { opened in
                        if !opened { message = "No app on this iPhone can open that link." }
                    }
                }
                Button("No", role: .cancel) { otherCode = nil }
            } else {
                Button("Copy text") { UIPasteboard.general.string = otherCode; otherCode = nil }
                Button("Scan again", role: .cancel) { otherCode = nil }
            }
        } message: {
            Text(otherLink?.absoluteString ?? otherCode ?? "")
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                defer { photoItem = nil }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let code = QRImageReader.read(data) else {
                    message = "No QR code found in that photo."
                    return
                }
                handle(code)
            }
        }
    }

    // MARK: - Pieces

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("UPI Scan").font(.system(.title2, design: .rounded).bold())
                healthPill
            }
            Spacer()
            Button { torch.toggle() } label: {
                Image(systemName: torch ? "flashlight.on.fill" : "flashlight.off.fill")
                    .font(.title3)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .foregroundStyle(.white)
    }

    /// Shows whether the chosen camera is working.
    private var healthPill: some View {
        let (icon, text, color): (String, String, Color) = switch health {
        case .starting: ("hourglass", "Starting \(lens.name) camera…", .white.opacity(0.7))
        case .ok: ("checkmark.circle.fill", "\(lens.name.capitalized) camera working", .green)
        case .noPicture: ("xmark.octagon.fill", "No picture from the \(lens.name) camera. It may be faulty.", .red)
        case .black: ("eye.slash.fill", "\(lens.name.capitalized) camera shows only black. Check nothing covers it; otherwise it may be faulty.", .orange)
        case .failed(let why): ("exclamationmark.triangle.fill", why, .red)
        }
        return Label(text, systemImage: icon)
            .font(.caption.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
            .animation(.easeInOut, value: health)
    }

    private var viewfinder: some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .strokeBorder(
                LinearGradient(colors: health.isProblem ? [.red, .orange] : [Palette.lilac, Palette.purple],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                style: StrokeStyle(lineWidth: 4, dash: [40, 18])
            )
            .frame(width: 260, height: 260)
            .scaleEffect(scanPulse ? 1.03 : 0.97)
            .opacity(scanning ? 1 : 0.3)
            .overlay(alignment: .bottom) {
                if scanning && health == .ok && zoom > 1.01 {
                    Text(String(format: "Auto-zoom %.1f×", zoom))
                        .font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Palette.purple.opacity(0.8), in: Capsule())
                        .offset(y: 30)
                        .transition(.opacity)
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { scanPulse = true }
            }
            .allowsHitTesting(false)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            if let message {
                Text(message)
                    .font(.footnote)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .onTapGesture { self.message = nil }
            } else {
                Text("Point at a UPI QR code. It zooms in by itself every 2 seconds if nothing is found.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                ForEach(Lens.allCases) { l in
                    let available = l.isAvailable
                    Button {
                        lens = l
                    } label: {
                        Text(l.label)
                            .font(.subheadline.bold())
                            .frame(width: 58, height: 40)
                            .background(lens == l ? AnyShapeStyle(Palette.purple) : AnyShapeStyle(.ultraThinMaterial),
                                        in: Capsule())
                            .overlay {
                                if lens == l && health.isProblem {
                                    Capsule().strokeBorder(.red, lineWidth: 2)
                                }
                            }
                    }
                    .disabled(!available)
                    .opacity(available ? 1 : 0.35)
                }
                Spacer()
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Photo", systemImage: "photo.on.rectangle")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.system(size: 48)).foregroundStyle(Palette.lilac)
            Text(permission == .notDetermined ? "Asking for camera…" : "Camera access is off")
                .font(.title3.bold())
            if permission == .denied || permission == .restricted {
                Text("Turn it on in Settings → ScanToPay → Camera, or pick a QR photo below.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent).tint(Palette.purple)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Palette.deep, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    // MARK: - Logic

    private func askCamera() async {
        if permission == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            permission = AVCaptureDevice.authorizationStatus(for: .video)
        }
        if !Lens.ultraWide.isAvailable, let first = Lens.allCases.first(where: \.isAvailable) { lens = first }
    }

    /// A website or app link in a non-UPI QR code, if there is one.
    private var otherLink: URL? { otherCode.flatMap(Self.link(in:)) }

    /// Recognises https://… links, bare "www.example.com" addresses, and app links
    /// such as whatsapp:// or tel:. Plain text returns nil.
    static func link(in text: String) -> URL? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(" "), !s.contains("\n") else { return nil }
        if let url = URL(string: s), let scheme = url.scheme?.lowercased(), !scheme.isEmpty {
            if scheme == "http" || scheme == "https" { return url.host != nil ? url : nil }
            if scheme == "wifi" { return nil }   // Wi-Fi password QR codes aren't links
            return url   // app links: whatsapp://, tel:, mailto:, maps://, etc.
        }
        // "www.example.com" or "example.com/page" without https://
        if s.contains("."), let url = URL(string: "https://" + s), let host = url.host,
           host.contains("."), host.split(separator: ".").last.map({ $0.count >= 2 }) == true {
            return url
        }
        return nil
    }

    private func handle(_ code: String) {
        message = nil
        found += 1
        torch = false
        if let p = UPIPayment(qrText: code) {
            payment = p
        } else {
            otherCode = code
        }
    }
}

private struct PaymentBox: Identifiable {
    let payment: UPIPayment
    var id: String { payment.raw }
}
