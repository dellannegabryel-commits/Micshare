import Foundation
import MicshareWire
import Network

/// Canal de controle WebSocket (JSON) com o PC: `hello` → `welcome`,
/// `mute`/`volume`, `ping`/`pong` e `stats` (1 Hz).
final class ControlSession: @unchecked Sendable {
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.micshare.control", qos: .utility)
    private let onOpen: @Sendable () -> Void
    private let onMessage: @Sendable (ControlMessage) -> Void
    private let onClose: @Sendable (String) -> Void
    private var closed = false

    /// - Parameters:
    ///   - onOpen: disparado quando a conexão está pronta (o handshake WS
    ///     terminou) — é o que o cabeçalho mostra como "controle no ar".
    ///   - onClose: disparado quando o controle cai, com o motivo.
    init(onOpen: @escaping @Sendable () -> Void,
         onMessage: @escaping @Sendable (ControlMessage) -> Void,
         onClose: @escaping @Sendable (String) -> Void) {
        self.onOpen = onOpen
        self.onMessage = onMessage
        self.onClose = onClose
    }

    func connect(host: String, port: UInt16) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host),
                                           port: NWEndpoint.Port(rawValue: port)!)
        // Network.framework não expõe `.websocket`: configuramos o upgrade
        // manualmente (mesmo wire do tokio-tungstenite do servidor Rust).
        let parameters = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)

        let connection = NWConnection(to: endpoint, using: parameters)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onOpen()
                self?.receive()
            case let .failed(error):
                print("[control] falha: \(error)")
                self?.close(motivo: "falha no controle: \(error.localizedDescription)")
            default:
                break
            }
        }
        connection.viabilityUpdateHandler = { [weak self] viable in
            if !viable { self?.close(motivo: "o controle perdeu a viabilidade") }
        }
        self.connection = connection
        connection.start(queue: queue)
    }

    func send(_ message: ControlMessage) {
        guard let connection, !closed else { return }
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "control", metadata: [metadata])
        connection.send(content: Data(message.json().utf8), contentContext: context,
                        isComplete: true, completion: .contentProcessed { _ in })
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, self.connection != nil else { return }
            if let data, let text = String(data: data, encoding: .utf8),
               let message = ControlMessage.parse(text) {
                self.onMessage(message)
            }
            if isComplete || error != nil {
                self.close(motivo: "o PC encerrou a conexão de controle")
                return
            }
            self.receive()
        }
    }

    func close(motivo: String = "a sessão de controle foi encerrada") {
        guard !closed else { return }
        closed = true
        connection?.cancel()
        connection = nil
        onClose(motivo)
    }

    deinit { connection?.cancel() }
}
