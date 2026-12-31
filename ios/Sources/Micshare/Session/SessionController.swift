import AVFoundation
import Combine
import Foundation
import MicshareWire

enum Phase: String {
    case idle, connecting, connected, streaming

    var label: String {
        switch self {
        case .idle: return "Ocioso"
        case .connecting: return "Conectando"
        case .connected: return "Conectado"
        case .streaming: return "Transmitindo"
        }
    }
}

struct Stats {
    var lossPct: Float = 0
    var bufferMs: UInt32 = 0
    var seqGaps: UInt32 = 0
    var reconnects: UInt32 = 0
    var latencyMs: Double = 0
    var latencyP95Ms: Double = 0
}

/// Orquestra descoberta → controle → captura de áudio, espelhando `MainViewModel`.
@MainActor
final class SessionController: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var server: DiscoveredServer?
    @Published private(set) var sessionId: String?
    @Published private(set) var codec: String?
    /// Codec escolhido pelo usuário (a preferência; o efetivo vem do `welcome`).
    @Published private(set) var codecChoice: String = MicshareProtocol.codecPCM16
    /// Prova do encoder neste aparelho — limita o seletor.
    @Published private(set) var codecProof: CodecProof = .notProven(reason: "probe não rodou")

    var codecOptions: [String] { CodecPlanner.availableCodecs(codecProof) }
    var codecUnavailableReason: String? { CodecPlanner.unavailableReason(codecProof) }
    @Published private(set) var muted = false
    @Published private(set) var volume: Float = 1
    @Published private(set) var stats = Stats()
    @Published private(set) var error: String?
    @Published private(set) var framesPerSecond = 0
    @Published private(set) var permissionNeeded = false
    /// Canal de controle (WS `:41236`) — independente do áudio.
    @Published private(set) var controlLink: LinkState = .idle
    /// Canal de áudio (UDP `:41235`) — independente do controle.
    @Published private(set) var audioLink: LinkState = .idle
    /// Nível do áudio capturado (dBFS), medido no callback da captura.
    @Published private(set) var level: AudioLevel = .silence

    let discovery = DiscoveryService()
    /// Entrada de áudio: porta escolhida e efeitos do sistema.
    let audioInput = AudioInput()

    private var control: ControlSession?
    private var capture: AudioCapture?
    /// Geração do canal de controle: callbacks de uma sessão velha são
    /// descartados (um `close` atrasado não pode derrubar a sessão nova).
    private var controlGeneration = 0

    /// Porta UDP informada pelo `welcome` (usada na re-negociação a quente).
    private var audioPort = UInt16(MicshareProtocol.audioPort)
    private var pingTimer: DispatchSourceTimer?
    private var pingId: UInt32 = 0
    private var offsetMs: Double?
    private var lastPongMs: Double?
    private var frameCount = 0
    private var totalFrames: UInt64 = 0
    private var fpsTimer: DispatchSourceTimer?
    /// Última publicação do nível (o nível sai a 25 Hz, o áudio a 100 fps).
    private var lastLevelAt = Date.distantPast

    init() {
        discovery.start()
        // O probe custa ~1,5 s de CPU: fora da main thread, e o seletor se
        // atualiza quando ele termina (Opus some se ele reprovar).
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proof = CodecProbe.run()
            DispatchQueue.main.async { self?.codecProof = proof }
        }
    }

    /// `true` quando o áudio está mesmo no ar (frames saindo).
    var audioNoAr: Bool { audioLink.isUp && phase == .streaming }

    /// Escolhe o codec; `planFor` filtra pela prova do probe.
    func setCodec(_ codec: String) {
        codecChoice = CodecPlanner.planFor(requested: codec, proof: codecProof)
    }

    func clearError() { error = nil }

    func connect(to server: DiscoveredServer) {
        guard phase == .idle else { return }
        self.server = server
        error = nil
        stats = Stats()
        openControl(to: server)
    }

    /// Reabre o controle com o mesmo PC — o caminho de áudio é recriado no
    /// `welcome` (o PC pode ter trocado de porta ou de codec).
    func reconnect() {
        guard let server else { return }
        error = nil
        openControl(to: server)
    }

    /// Abre a sessão de controle e manda o `hello`.
    private func openControl(to server: DiscoveredServer) {
        phase = .connecting
        controlLink = .connecting
        // A sessão velha é encerrada: a geração abaixo torna obsoletos os
        // callbacks dela, então um `close` atrasado não derruba a sessão nova.
        control?.close()
        controlGeneration += 1
        let geracao = controlGeneration
        let session = ControlSession(
            onOpen: { [weak self] in
                Task { @MainActor in
                    guard let self, self.controlGeneration == geracao else { return }
                    self.controlLink = .up
                }
            },
            onMessage: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.controlGeneration == geracao else { return }
                    self.handle(message)
                }
            },
            onClose: { [weak self] motivo in
                Task { @MainActor in
                    guard let self, self.controlGeneration == geracao else { return }
                    self.handleClose(motivo: motivo)
                }
            }
        )
        control = session
        do {
            session.connect(host: server.host, port: server.ctrlPort)
            session.send(.hello(version: MicshareProtocol.version, token: server.code,
                                sampleRate: MicshareProtocol.sampleRate, channels: MicshareProtocol.channels,
                                codec: CodecPlanner.planFor(requested: codecChoice, proof: codecProof),
                                frameMs: UInt16(MicshareProtocol.frameMs),
                                // Só o que o probe comprovou neste aparelho.
                                codecs: CodecPlanner.helloCodecs(codecProof)))
        } catch {
            self.error = "falha ao conectar em \(server.host): \(error.localizedDescription)"
            phase = .idle
            control = nil
            controlLink = .down(error.localizedDescription)
        }
    }

    func disconnect() {
        // O fechamento intencional não é queda de link: o `phase` cai antes
        // para o `handleClose` (que chega assíncrono) não reportar queda.
        phase = .idle
        control?.send(.bye)
        control?.close()
        control = nil
        // Invalida callbacks ainda na fila: um `welcome` atrasado não pode
        // ressuscitar a sessão que o usuário acabou de fechar.
        controlGeneration += 1
        stopStreaming()
        pingTimer?.cancel()
        pingTimer = nil
        discovery.start()
        phase = .idle
        server = nil
        sessionId = nil
        codec = nil
        error = nil
        stats = Stats()
        controlLink = .idle
    }

    private func handle(_ message: ControlMessage) {
        switch message {
        case let .welcome(sessionId, audioPort, _, negotiated, muted, volume):
            self.sessionId = sessionId
            codec = negotiated
            self.muted = muted
            self.volume = volume
            phase = .connected
            controlLink = .up
            discovery.stop()
            startPingLoop()
            // `welcome.codec` é vinculante: o celular codifica o que o PC
            // concedeu, não o que o usuário pediu. É isso que impede o buraco
            // negro com um PC sem decoder Opus.
            startStreaming(port: audioPort, codec: negotiated)

        case let .stats(lossPct, bufferMs, seqGaps, reconnects, latencyMs, latencyP95Ms):
            stats = Stats(lossPct: lossPct, bufferMs: bufferMs, seqGaps: seqGaps,
                          reconnects: reconnects, latencyMs: latencyMs, latencyP95Ms: latencyP95Ms)

        // Re-negociação em quente: o PC trocou o codec (ou aceitou nosso
        // downgrade). Reinicia o streaming com o novo, sem derrubar a sessão.
        case let .codec(novo):
            codec = novo
            if phase == .streaming {
                stopStreaming()
                startStreaming(port: audioPort, codec: novo)
            }

        case let .pong(_, t0, t1):
            let now = phoneClockMs()
            let rtt = now - t0
            if rtt >= 0 { offsetMs = t1 - t0 - rtt / 2 }

        case let .error(code, message):
            error = "\(code): \(message)"

        case .bye:
            handleClose(motivo: "o PC encerrou a sessão")

        default:
            break
        }
    }

    /// O controle caiu. O áudio é outro link: ele continua no ar e a UI
    /// mostra o que ainda funciona (mute local; ganho e métricas, não).
    private func handleClose(motivo: String) {
        guard phase != .idle else { return }
        controlLink = .down(motivo)
        pingTimer?.cancel()
        pingTimer = nil
        control = nil
        // As métricas vinham pelo controle: sem ele, elas envelhecem. Zera
        // para a UI não mostrar latência velha como se fosse de agora.
        stats = Stats()
        // Volta a procurar PCs: o beacon do PC continua chegando e é o caminho
        // para reconectar o controle.
        discovery.start()
    }

    func toggleMute() {
        muted.toggle()
        // O mute é local (flag no frame) — funciona mesmo sem controle.
        capture?.setMuted(muted)
        control?.send(.mute(muted))
    }

    func setVolume(_ value: Float) {
        let clamped = min(max(value, 0), 4)
        volume = clamped
        control?.send(.volume(clamped))
    }

    private func startStreaming(port: UInt16, codec: String) {
        guard let host = server?.host else { return }
        audioPort = port
        // Re-handshake: o caminho de áudio é recriado (porta e codec podem ter
        // mudado do outro lado).
        if capture != nil { stopStreaming() }
        let capture = AudioCapture { [weak self] frame in
            // Nível medido aqui: o frame já é o PCM capturado (fora do render).
            let medido = AudioLevel.measure(pcm: frame.pcm)
            Task { @MainActor in self?.registrarFrame(medido) }
        }
        // O encoder caiu no meio da stream: o PC precisa parar de esperar Opus.
        capture.onCodecFallback = { [weak self] novo in
            Task { @MainActor in
                guard let self else { return }
                self.codec = novo
                self.control?.send(.codec(novo))
            }
        }
        self.capture = capture
        capture.setMuted(muted)
        do {
            if awaitMicrophonePermission() {
                try capture.start(
                    host: host, port: port, codec: codec,
                    mode: audioInput.sessionMode,
                    onLink: { [weak self] noAr, motivo in
                        Task { @MainActor in self?.setAudioLink(noAr: noAr, motivo: motivo) }
                    }
                )
                self.codec = captureCodecInUse(capture, pedido: codec)
                phase = .streaming
                audioLink = .up
                audioInput.markSessionActive(true)
                startFpsLoop()
            } else {
                permissionNeeded = true
                error = "permissão de microfone negada — habilite em Ajustes"
            }
        } catch {
            self.error = "falha no áudio: \(error.localizedDescription)"
        }
    }

    /// Codec que de fato está no ar: se o `start` não conseguiu abrir o encoder,
    /// é PCM — mostrar o valor pedido seria mentir na UI.
    private func captureCodecInUse(_ capture: AudioCapture, pedido: String) -> String {
        pedido == MicshareProtocol.codecOpus && !capture.isUsingOpus
            ? MicshareProtocol.codecPCM16
            : pedido
    }

    private func stopStreaming() {
        capture?.stop()
        capture = nil
        fpsTimer?.cancel()
        fpsTimer = nil
        framesPerSecond = 0
        audioLink = .idle
        audioInput.markSessionActive(false)
        level = .silence
    }

    /// Publica o nível medido a 25 Hz — mais que o olho precisa, e de menos
    /// que o número de frames por segundo (100 fps).
    private func registrarFrame(_ medido: (rms: Float, peak: Float)) {
        frameCount += 1
        totalFrames += 1
        let agora = Date()
        guard agora.timeIntervalSince(lastLevelAt) >= 0.04 else { return }
        lastLevelAt = agora
        level = AudioLevel(rmsDb: medido.rms, peakDb: medido.peak,
                           frames: totalFrames, updatedAt: agora)
    }

    private func setAudioLink(noAr: Bool, motivo: String?) {
        audioLink = noAr ? .up : .down(motivo ?? "o socket UDP de áudio falhou")
    }

    private func awaitMicrophonePermission() -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined:
            let box = PermissionBox()
            AVCaptureDevice.requestAccess(for: .audio) { result in
                box.granted = result
                box.semaphore.signal()
            }
            box.semaphore.wait()
            return box.granted
        default: return false
        }
    }

    private func startPingLoop() {
        pingTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                self.pingId += 1
                self.control?.send(.ping(id: self.pingId, t0Ms: self.phoneClockMs(), offsetMs: self.offsetMs))
            }
        }
        timer.resume()
        pingTimer = timer
    }

    private func startFpsLoop() {
        fpsTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.framesPerSecond = self.frameCount
                self.frameCount = 0
            }
        }
        timer.resume()
        fpsTimer = timer
    }

    /// Mesmo domínio do `capture_ts` (u32 ms). `mach_absolute_time` é monotônico.
    private func phoneClockMs() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds / 1_000_000 & 0xFFFF_FFFF)
    }

    deinit {
        pingTimer?.cancel()
        fpsTimer?.cancel()
    }
}


/// Caixa de sincronização para o callback de permissão (evita captura mutável).
private final class PermissionBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    var granted = false
}
