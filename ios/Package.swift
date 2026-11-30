// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Micshare",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool: exatamente um produto de biblioteca representa o app.
        .library(name: "Micshare", targets: ["Micshare"]),
    ],
    targets: [
        .target(name: "Micshare"),
    ]
)
