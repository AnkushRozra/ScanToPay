// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "UPIScan",
    platforms: [
        .iOS(.v18),
    ],
    products: [
        // An xtool project should contain exactly one library product,
        // representing the main app.
        .library(
            name: "UPIScan",
            targets: ["UPIScan"]
        ),
    ],
    targets: [
        .target(
            name: "UPIScan"
        ),
    ]
)
