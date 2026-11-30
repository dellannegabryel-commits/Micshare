import Foundation

/// Beacon JSON anunciado pelo PC (`docs/arquitetura.md` §6).
struct Beacon: Decodable {
    let app: String
    let v: Int
    let name: String
    let audioPort: Int
    let ctrlPort: Int
    let pair: Bool?
    let code: String?
}

struct DiscoveredServer: Identifiable, Equatable {
    var id: String { host }
    let host: String
    let name: String
    let ctrlPort: UInt16
    let audioPort: UInt16
    let pair: Bool
    let code: String
    var lastSeen: Date

    static func == (lhs: DiscoveredServer, rhs: DiscoveredServer) -> Bool {
        lhs.host == rhs.host && lhs.name == rhs.name && lhs.ctrlPort == rhs.ctrlPort && lhs.audioPort == rhs.audioPort
    }
}

/// `{"t":"probe"}` — fallback quando o broadcast é filtrado pela rede.
let discoveryProbe: Data = Data(#"{"t":"probe"}"#.utf8)
