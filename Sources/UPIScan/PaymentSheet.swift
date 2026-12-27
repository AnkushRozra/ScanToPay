import SwiftUI

/// Shows who you're paying, then hands the payment to a UPI app.
/// The amount is optional: left blank, the QR goes to the UPI app exactly as
/// scanned and you type the amount there (UPI apps trust that more).
/// The PIN is only ever entered in the UPI app.
struct PaymentSheet: View {
    let payment: UPIPayment
    var onDone: () -> Void

    @State private var amount = ""
    @State private var error: String?
    @State private var info: String?
    @State private var copied = false
    @FocusState private var amountFocused: Bool
    @State private var installed: Set<UPIApp> = []

    private var amountLocked: Bool { payment.amount != nil }
    private var amountValid: Bool {
        if amountLocked || amount.isEmpty { return true }
        guard let v = Double(amount), v > 0 else { return false }
        return v <= 100_000
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    payeeCard
                    amountCard
                    if let info {
                        Label(info, systemImage: "doc.on.clipboard.fill")
                            .font(.footnote).foregroundStyle(Palette.lilac)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            // Pinned to the bottom: rises above the keypad, so both buttons stay visible.
            .safeAreaInset(edge: .bottom) {
                appButtons
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .background(.ultraThinMaterial)
            }
            .background(LinearGradient(colors: [Palette.deep.opacity(0.6), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("Pay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Scan again", action: onDone) }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { amountFocused = false }.bold()
                }
            }
            .onAppear { installed = Set(UPIApp.allCases.filter(\.isInstalled)) }
        }
    }

    private var payeeCard: some View {
        VStack(spacing: 10) {
            Image(systemName: payment.isMerchant ? "storefront.fill" : "person.crop.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Palette.lilac)
            Text(payment.payeeName ?? "Unknown name")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(payment.payeeAddress)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                tag(payment.isMerchant ? "Merchant" : "Personal",
                    payment.isMerchant ? "checkmark.seal.fill" : "person.fill")
                if payment.isSigned { tag("Signed QR", "signature") }
                Button {
                    UIPasteboard.general.string = payment.payeeAddress
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy UPI ID", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(amountLocked ? "Amount" : "Amount (optional)").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("₹").font(.system(size: 34, weight: .bold, design: .rounded))
                if let fixed = payment.amount {
                    Text(fixed).font(.system(size: 40, weight: .bold, design: .rounded))
                    Spacer()
                    Text("set by QR").font(.caption).foregroundStyle(.secondary)
                } else {
                    TextField("Enter in UPI app", text: $amount)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                }
            }
            if let fixedNote = payment.note {
                Text("Note: \(fixedNote)").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var appButtons: some View {
        VStack(spacing: 10) {
            // Google Pay on the left, CRED on the right.
            HStack(spacing: 12) {
                ForEach(UPIApp.allCases) { app in
                    let isInstalled = installed.contains(app)
                    Button { pay(with: app) } label: {
                        // Compact so both fit above the keypad.
                        HStack(spacing: 10) {
                            Image(systemName: app.symbol).font(.system(size: 26))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                                Text(usesCopyAndOpen(app) ? "Copies UPI ID" : (isInstalled ? "Installed" : "Not found"))
                                    .font(.caption2.bold())
                                    .foregroundStyle(isInstalled ? Color.green : Color.white.opacity(0.6))
                            }
                        }
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .background(
                            isInstalled
                                ? AnyShapeStyle(LinearGradient(colors: [Palette.purple, Palette.deep], startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(.white.opacity(0.1)),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                    }
                    .foregroundStyle(.white)
                    .disabled(!amountValid)
                    .opacity(amountValid ? (isInstalled ? 1 : 0.6) : 0.4)
                }
            }
            if !amountValid {
                Text("Enter an amount up to ₹1,00,000, or leave it blank.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func tag(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Palette.purple.opacity(0.3), in: Capsule())
    }

    private func usesCopyAndOpen(_ app: UPIApp) -> Bool {
        app.blocksLinkedPersonalPayments() && !payment.isMerchant
    }

    private func pay(with app: UPIApp) {
        error = nil
        info = nil
        if usesCopyAndOpen(app) {
            UIPasteboard.general.string = payment.payeeAddress
            copied = true
            info = "UPI ID copied. In \(app.name), tap “Pay UPI ID or number” and paste it."
            UPIApp.open(app.homeURLs) { opened in
                if !opened { error = "\(app.name) didn't open. The UPI ID is copied, so you can open it yourself." }
            }
            return
        }
        let cleanAmount = amountLocked ? nil : formatted(amount)
        let urls = payment.urls(for: app, amount: cleanAmount, note: nil)
        UPIApp.open(urls) { opened in
            if !opened {
                error = "\(app.name) didn't open. It may not be installed. Try the other app, or copy the UPI ID."
            }
        }
    }

    private func formatted(_ text: String) -> String? {
        guard let v = Double(text), v > 0 else { return nil }
        return String(format: "%.2f", v)
    }
}
