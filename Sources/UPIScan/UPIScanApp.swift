import SwiftUI

@main
struct UPIScanApp: App {
    var body: some Scene {
        WindowGroup {
            ScannerView()
                .preferredColorScheme(.dark)
        }
    }
}

enum Palette {
    static let purple = Color(red: 0.62, green: 0.49, blue: 0.95)
    static let lilac = Color(red: 0.80, green: 0.72, blue: 1.00)
    static let deep = Color(red: 0.30, green: 0.18, blue: 0.66)
}
