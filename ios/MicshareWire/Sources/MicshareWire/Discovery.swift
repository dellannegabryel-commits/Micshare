import Foundation

/// Beacon JSON anunciado pelo PC (`docs/arquitetura.md` §6).
public struct Beacon: Decodable, Sendable {
    public let app: String
    public let v: Int
    public let name: String
    public let audioPort: Int
    public let ctrlPort: Int
    public let pair: Bool?
    public let code: String?
}

public struct DiscoveredServer: Identifiable, Equatable, Sendable {
    public var id: String { host }
    public let host: String
    public let name: String
    public let ctrlPort: UInt16
    public let audioPort: UInt16
    public let pair: Bool
    public let code: String
    public var lastSeen: Date

    public init(host: String, name: String, ctrlPort: UInt16, audioPort: UInt16,
                pair: Bool, code: String, lastSeen: Date) {
        self.host = host
        self.name = name
        self.ctrlPort = ctrlPort
        self.audioPort = audioPort
        self.pair = pair
        self.code = code
        self.lastSeen = lastSeen
    }

    public static func == (lhs: DiscoveredServer, rhs: DiscoveredServer) -> Bool {
        lhs.host == rhs.host && lhs.name == rhs.name && lhs.ctrlPort == rhs.ctrlPort && lhs.audioPort == rhs.audioPort
    }
}

/// `{"t":"probe"}` — fallback quando o broadcast é filtrado pela rede.
public let discoveryProbe: Data = Data(#"{"t":"probe"}"#.utf8)
