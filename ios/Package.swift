// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Micshare",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool: exatamente um produto de biblioteca representa o app. O
        // Planner do xtool aborta com "Multiple library products were found"
        // se houver mais de um (Sources/PackLib/Planner.swift) — por isso o
        // contrato do wire é um PACOTE separado, não um produto deste.
        .library(name: "Micshare", targets: ["Micshare"]),
    ],
    dependencies: [
        // Contrato do wire: header de áudio, JSON de controle, beacon e gate
        // de codec. Foundation-only, então o mesmo módulo é compilado e
        // testado no Linux em ios/wire-tests. Não existe cópia do código de
        // wire: o app consome exatamente o que os testes verificam.
        .package(path: "MicshareWire"),
    ],
    targets: [
        .target(
            name: "Micshare",
            dependencies: [.product(name: "MicshareWire", package: "MicshareWire")]
        ),
    ]
)
