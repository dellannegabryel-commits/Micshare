import Combine
import Foundation

#if canImport(UIKit)
import UIKit
#endif

/// Mantém a tela acesa enquanto o transmissor está no ar.
///
/// O `idleTimer` do iOS apaga a tela depois de ~30 s sem toque — num app que
/// vira microfone do PC isso derruba a sessão sem aviso. O estado vive fora
/// da view para o flag não "voltar" sozinho quando a UI é recriada.
@MainActor
final class KeepAwake: ObservableObject {
    @Published var enabled: Bool = false {
        didSet { apply() }
    }

    /// Aplica o flag no sistema (e reidrata ao virar a tela).
    func apply() {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = enabled
        #endif
    }
}
