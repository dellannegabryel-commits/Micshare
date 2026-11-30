import Foundation
import Network

/// Envia um datagrama UDP por frame de áudio (porta anunciada no `welcome`).
final class AudioSender {
    private let connection: NWConnection

    init(host: String, port: UInt16) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host),
                                           port: NWEndpoint.Port(rawValue: port)!)
        connection = NWConnection(to: endpoint, using: .udp)
        connection.start(queue: .global(qos: .userInitiated))
    }

    func send(_ datagram: Data) {
        connection.send(content: datagram, completion: .contentProcessed { _ in })
    }

    deinit { connection.cancel() }
}
