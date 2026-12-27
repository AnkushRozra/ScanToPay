import Foundation

/// A parsed `upi://pay?...` link from a QR code.
struct UPIPayment: Equatable {
    /// All query items exactly as they were in the QR (order kept), so merchant
    /// fields like `mc`, `tr`, `mode` and `sign` reach the UPI app untouched.
    let items: [URLQueryItem]
    let raw: String

    var payeeAddress: String { value("pa") ?? "" }
    var payeeName: String? { value("pn") }
    var amount: String? { value("am").flatMap { $0.isEmpty ? nil : $0 } }
    var note: String? { value("tn") }
    var currency: String { value("cu") ?? "INR" }
    /// Merchant QRs usually carry a merchant code; signed QRs must not be changed.
    var isMerchant: Bool { value("mc") != nil }
    var isSigned: Bool { value("sign") != nil }

    init?(qrText: String) {
        let text = qrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text),
              comps.scheme?.lowercased() == "upi",
              let items = comps.queryItems,
              let pa = items.first(where: { $0.name.lowercased() == "pa" })?.value,
              pa.contains("@")
        else { return nil }
        self.items = items
        self.raw = text
    }

    private func value(_ key: String) -> String? {
        items.first { $0.name.lowercased() == key }?.value
    }

    /// Builds the link for a UPI app. Only adds an amount/note when the QR
    /// didn't have one; never rewrites fields that were already in the QR.
    /// Links to try for an app, in order (apps change their link formats over time).
    func urls(for app: UPIApp, amount newAmount: String?, note newNote: String?) -> [URL] {
        app.prefixes.compactMap { url(prefix: $0, amount: newAmount, note: newNote) }
    }

    private func url(prefix: String, amount newAmount: String?, note newNote: String?) -> URL? {
        // Keep the QR's original query text byte-for-byte; only append new fields.
        var query = URLComponents(string: raw)?.percentEncodedQuery ?? ""
        var extra: [URLQueryItem] = []
        if amount == nil, let a = newAmount, !a.isEmpty {
            extra.append(URLQueryItem(name: "am", value: a))
            if value("cu") == nil { extra.append(URLQueryItem(name: "cu", value: "INR")) }
        }
        if note == nil, let n = newNote, !n.isEmpty {
            extra.append(URLQueryItem(name: "tn", value: n))
        }
        if !extra.isEmpty {
            var comps = URLComponents()
            comps.queryItems = extra
            let added = (comps.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
            query += (query.isEmpty ? "" : "&") + added
        }
        return URL(string: prefix + query)
    }
}

