// swift-tools-version: 6.0
import PackageDescription

// Wire puro, testável no Linux (sem AVFoundation/Network).
let package = Package(
    name: "MicshareWire",
    targets: [
        .target(name: "MicshareWire"),
        .testTarget(name: "MicshareWireTests", dependencies: ["MicshareWire"]),
    ]
)
