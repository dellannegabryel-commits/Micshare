import Combine
import Foundation
import MicshareWire
import Network

/// Escuta o beacon UDP do PC na porta 41234 e envia probes periódicos
/// (broadcast global + broadcast da sub-rede) como fallback.
@MainActor
final class DiscoveryService: ObservableObject {
    @Published private(set) var servers: [DiscoveredServer] = []
    @Published private(set) var scanning = false

    private var listener: NWListener?
    private var probeTimer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.micshare.discovery", qos: .utility)

    private static let ttl: TimeInterval = 5

    func start() {
        guard listener == nil else { return }
        scanning = true
        do {
            let listener = try NWListener(using: .udp, on: NWEndpoint.Port(rawValue: MicshareProtocol.discoveryPort)!)
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: self?.queue ?? .global())
                Task { @MainActor in self?.receive(from: connection) }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            scanning = false
        }
        startProbes()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        probeTimer?.cancel()
        probeTimer = nil
        scanning = false
    }

    func refresh() { sendProbes() }

    private func receive(from connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 512) { [weak self] data, _, _, error in
            guard error == nil, let data else { connection.cancel(); return }
            if let beacon = try? JSONDecoder().decode(Beacon.self, from: data),
               beacon.app == "micshare",
               case let .hostPort(host, _) = connection.endpoint,
               let audioPort = UInt16(exactly: beacon.audioPort),
               let ctrlPort = UInt16(exactly: beacon.ctrlPort) {
                let server = DiscoveredServer(
                    host: "\(host)", name: beacon.name, ctrlPort: ctrlPort, audioPort: audioPort,
                    pair: beacon.pair ?? false, code: beacon.code ?? "", lastSeen: Date()
                )
                Task { @MainActor in self?.upsert(server) }
            }
            Task { @MainActor in self?.receive(from: connection) }
        }
    }

    private func upsert(_ server: DiscoveredServer) {
        let now = Date()
        var result: [DiscoveredServer] = []
        for existing in servers where existing.id != server.id && now.timeIntervalSince(existing.lastSeen) <= Self.ttl {
            result.append(existing)
        }
        result.append(server)
        servers = result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func startProbes() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in
            Task { @MainActor in self?.sendProbes() }
        }
        timer.resume()
        probeTimer = timer
    }

    /// Broadcast global + broadcast calculado da sub-rede Wi-Fi (mesma estratégia do Android).
    private func sendProbes() {
        for target in ["255.255.255.255"] + subnetBroadcasts() {
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(target),
                                               port: NWEndpoint.Port(rawValue: MicshareProtocol.discoveryPort)!)
            let connection = NWConnection(to: endpoint, using: .udp)
            connection.stateUpdateHandler = { state in
                if case .ready = state {
                    connection.send(content: discoveryProbe, completion: .contentProcessed { _ in connection.cancel() })
                } else if case .failed = state {
                    connection.cancel()
                }
            }
            connection.start(queue: queue)
        }
    }

    private func subnetBroadcasts() -> [String] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let addresses = pointer else { return [] }
        defer { freeifaddrs(addresses) }
        var result: [String] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = addresses
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let sa = current.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  let mask = current.pointee.ifa_netmask else { continue }
            let ip = withUnsafePointer(to: sa) { ptr in
                ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            }
            let netmask = withUnsafePointer(to: mask) { ptr in
                ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            }
            let broadcast = ip | ~netmask
            let string = withUnsafeBytes(of: broadcast) { raw in
                "\(raw[0]).\(raw[1]).\(raw[2]).\(raw[3])"
            }
            if string != "255.255.255.255" { result.append(string) }
        }
        return result
    }
}
