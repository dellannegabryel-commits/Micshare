// swift-tools-version: 6.0
import PackageDescription

// Testes do contrato do wire, num pacote separado do app.
//
// Depende só do módulo compartilhado `MicshareWire` (Foundation-only), então
// roda no Linux sem macOS — o target do app (AVFoundation/Network) continua
// exigindo Mac para compilar.
//
// Antes these testes usavam uma CÓPIA do código de wire, mantida em sincronia
// por scripts/check-ios-wire-sync.mjs. Agora eles testam o módulo real: o
// que o app executa no iPhone é exatamente o que é verificado aqui.
let package = Package(
    name: "MicshareWireTests",
    dependencies: [
        .package(path: "../MicshareWire"),
    ],
    targets: [
        .testTarget(
            name: "MicshareWireTests",
            dependencies: [.product(name: "MicshareWire", package: "MicshareWire")]
        ),
    ]
)
