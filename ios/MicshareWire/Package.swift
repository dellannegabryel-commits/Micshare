// swift-tools-version: 6.0
import PackageDescription

// Contrato do wire format do Micshare: header de áudio binário, JSON de
// controle, beacon de descoberta e o gate de codec.
//
// Foundation-only de propósito: este pacote é compilado e testado no Linux
// (ver ../wire-tests), sem AVFoundation e sem Mac.
//
// É a ÚNICA cópia do código de wire. O app iOS (../) e o pacote de testes
// consomem este mesmo módulo — não há duas implementações para divergir.
let package = Package(
    name: "MicshareWire",
    products: [
        .library(name: "MicshareWire", targets: ["MicshareWire"]),
    ],
    targets: [
        .target(name: "MicshareWire"),
    ]
)
