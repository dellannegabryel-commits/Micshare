import Foundation
import Network

/// Envia um datagrama UDP por frame de áudio (porta anunciada no `welcome`).
final class AudioSender {
    private let connection: NWConnection

    /// - Parameters:
    ///   - onReady: o socket UDP subiu — o link de áudio está no ar.
    ///   - onFailure: o socket caiu (o motivo vai para a UI).
    init(host: String, port: UInt16,
         onReady: @escaping @Sendable () -> Void,
         onFailure: @escaping @Sendable (String) -> Void) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host),
                                           port: NWEndpoint.Port(rawValue: port)!)
        connection = NWConnection(to: endpoint, using: .udp)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                onReady()
            case let .failed(error):
                onFailure(error.localizedDescription)
            default:
                break
            }
        }
        connection.start(queue: .global(qos: .userInitiated))
    }

    func send(_ datagram: Data) {
        connection.send(content: datagram, completion: .contentProcessed { _ in })
    }

    deinit { connection.cancel() }
}
