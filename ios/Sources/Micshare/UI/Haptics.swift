import Foundation

/// Tipos de retorno tátil do app (sem lib externa).
enum MsHaptic {
    case light
    case medium
    case rigid
    case soft
    case success
    case warning
    case failure
}

/// Retorno tátil: `UIImpactFeedbackGenerator` para ações e
/// `UINotificationFeedbackGenerator` para eventos de link (subiu, caiu,
/// degradou). Chamar na main thread. No macOS (que o manifesto também
/// declara) vira no-op.
enum MsHaptics {
    static func play(_ kind: MsHaptic) {
        #if canImport(UIKit)
        switch kind {
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .medium:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .rigid:
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .soft:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .failure:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        #endif
    }
}
