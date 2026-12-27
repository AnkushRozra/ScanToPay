import UIKit

/// UPI apps we can hand a payment to. Each has a few known link formats,
/// tried in order, because apps change them between versions.
enum UPIApp: String, CaseIterable, Identifiable {
    // Order = left to right on the payment screen.
    case gpay, cred

    var id: String { rawValue }

    var name: String {
        switch self {
        case .gpay: "Google Pay"
        case .cred: "CRED"
        }
    }

    var prefixes: [String] {
        switch self {
        case .gpay: ["gpay://upi/pay?", "tez://upi/pay?"]
        case .cred: ["credpay://upi/pay?", "cred://upi/pay?"]
        }
    }

    /// Links that just open the app's home screen (no payment filled in).
    var homeURLs: [URL] {
        prefixes.compactMap { $0.components(separatedBy: ":").first }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .compactMap { URL(string: "\($0)://") }
    }

    /// Google Pay declines personal (P2P) payments opened from other apps,
    /// even ₹1 with no amount, showing a misleading "bank limit" error.
    func blocksLinkedPersonalPayments() -> Bool { self == .gpay }

    var symbol: String {
        switch self {
        case .gpay: "g.circle.fill"
        case .cred: "creditcard.circle.fill"
        }
    }

    /// True if iOS reports one of this app's link schemes as installed.
    /// (Schemes must be listed under LSApplicationQueriesSchemes in Info.plist.)
    @MainActor var isInstalled: Bool {
        prefixes.contains { prefix in
            guard let scheme = prefix.components(separatedBy: ":").first,
                  let url = URL(string: "\(scheme)://") else { return false }
            return UIApplication.shared.canOpenURL(url)
        }
    }

    /// Opens the first link this app accepts. Calls back with false if none worked.
    @MainActor static func open(_ urls: [URL], completion: @escaping (Bool) -> Void) {
        guard let first = urls.first else { completion(false); return }
        let rest = Array(urls.dropFirst())
        if let scheme = first.scheme, let probe = URL(string: "\(scheme)://"),
           !UIApplication.shared.canOpenURL(probe), !rest.isEmpty {
            open(rest, completion: completion)
            return
        }
        UIApplication.shared.open(first) { ok in
            if ok { completion(true) } else { open(rest, completion: completion) }
        }
    }
}
