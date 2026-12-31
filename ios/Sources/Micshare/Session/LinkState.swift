import Foundation

/// Estado de um dos dois links do protocolo.
///
/// O controle (WS `:41236`) e o áudio (UDP `:41235`) são canais
/// independentes: um pode cair enquanto o outro continua. A UI mostra os dois
/// separadamente para não mentir sobre o que ainda funciona.
enum LinkState: Equatable {
    /// Nada foi tentado ainda.
    case idle
    /// Conexão em andamento.
    case connecting
    /// No ar.
    case up
    /// Caiu — o motivo vai para a UI.
    case down(String)

    var isUp: Bool { self == .up }
    var isDown: Bool { if case .down = self { return true }; return false }

    /// Rótulo curto para o cabeçalho.
    var label: String {
        switch self {
        case .idle: return "AGUARDANDO"
        case .connecting: return "CONECTANDO"
        case .up: return "NO AR"
        case .down: return "CAÍDO"
        }
    }

    /// Motivo da queda (nil quando não caiu).
    var reason: String? {
        if case let .down(reason) = self { return reason }
        return nil
    }
}
