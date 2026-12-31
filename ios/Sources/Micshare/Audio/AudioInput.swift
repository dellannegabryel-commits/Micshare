import AVFoundation
import Combine
import Foundation

/// Entrada de áudio do iOS: porta escolhida e efeitos do sistema.
///
/// Espelha o `AudioInputSection` do Android (fonte + microfone + AGC), com as
/// equivalentes do iOS: a porta de entrada da `AVAudioSession` e o modo
/// `voiceChat` (que liga o cancelamento de eco e o filtro de ruído do
/// sistema) contra `measurement` (sinal cru, sem AGC).
@MainActor
final class AudioInput: ObservableObject {
    /// Efeitos do sistema (AEC/NS) via modo `voiceChat` da `AVAudioSession`.
    @Published private(set) var effectsEnabled = true
    /// UID da porta preferida (`nil` = padrão do sistema).
    @Published private(set) var preferredPortUID: String?
    /// Portas de entrada disponíveis (o iOS só as revela com a sessão ativa).
    @Published private(set) var inputs: [AVAudioSessionPortDescription] = []
    /// Nome da rota de entrada em uso.
    @Published private(set) var activeInput = "—"
    /// Última falha ao aplicar modo ou porta.
    @Published private(set) var lastError: String?

    /// `true` quando a sessão de áudio está ativa (o iOS só aceita modo e
    /// porta preferences com a sessão viva).
    private var sessionActive = false

    /// Modo da sessão correspondente aos efeitos escolhidos.
    var sessionMode: AVAudioSession.Mode { effectsEnabled ? .voiceChat : .measurement }

    /// Recarrega a lista de entradas (o iOS só a revela com a sessão ativa).
    func refresh() {
        let session = AVAudioSession.sharedInstance()
        inputs = session.availableInputs ?? []
        activeInput = session.currentRoute.inputs.first?.portName ?? "—"
        if let uid = preferredPortUID, !inputs.contains(where: { $0.uid == uid }) {
            preferredPortUID = nil
        }
    }

    /// Escolhe a porta de entrada (`nil` = padrão do sistema).
    func select(portUID: String?) {
        preferredPortUID = portUID
        applyPort()
    }

    /// Liga ou desliga os efeitos do sistema.
    func setEffects(_ enabled: Bool) {
        effectsEnabled = enabled
        applyMode()
    }

    /// Aplica modo e porta — chamado depois de a captura subir, para a
    /// `setCategory` (que reseta o modo) não apagar a escolha.
    func applyToSession() {
        applyMode()
        applyPort()
    }

    /// A sessão de áudio ficou ativa (a captura subiu).
    func markSessionActive(_ active: Bool) {
        sessionActive = active
        if active { applyToSession() }
    }

    private func applyMode() {
        guard sessionActive else { return }
        do {
            try AVAudioSession.sharedInstance().setMode(sessionMode)
            lastError = nil
        } catch {
            lastError = "não foi possível aplicar o modo de voz: \(error.localizedDescription)"
        }
    }

    private func applyPort() {
        guard sessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        guard let uid = preferredPortUID,
              let port = session.availableInputs?.first(where: { $0.uid == uid }) else { return }
        do {
            try session.setPreferredInput(port)
            lastError = nil
        } catch {
            lastError = "não foi possível trocar a entrada: \(error.localizedDescription)"
        }
    }
}
