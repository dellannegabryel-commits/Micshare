import AVFoundation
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

    let discovery = DiscoveryService()

    private var control: ControlSession?
    private var capture: AudioCapture?

    /// Porta UDP informada pelo `welcome` (usada na re-negociação a quente).
    private var audioPort = UInt16(MicshareProtocol.audioPort)
    private var pingTimer: DispatchSourceTimer?
    private var pingId: UInt32 = 0
    private var offsetMs: Double?
    private var lastPongMs: Double?
    private var frameCount = 0
    private var fpsTimer: DispatchSourceTimer?

    init() {
        discovery.start()
        // O probe custa ~1,5 s de CPU: fora da main thread, e o seletor se
        // atualiza quando ele termina (Opus some se ele reprovar).
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proof = CodecProbe.run()
            DispatchQueue.main.async { self?.codecProof = proof }
        }
    }

    /// Escolhe o codec; `planFor` filtra pela prova do probe.
    func setCodec(_ codec: String) {
        codecChoice = CodecPlanner.planFor(requested: codec, proof: codecProof)
    }

    func clearError() { error = nil }

    func connect(to server: DiscoveredServer) {
        guard phase == .idle else { return }
        phase = .connecting
        self.server = server
        error = nil
        stats = Stats()

        let session = ControlSession(
            onMessage: { [weak self] message in
                Task { @MainActor in self?.handle(message) }
            },
            onClose: { [weak self] in
                Task { @MainActor in self?.handleClose() }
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
        }
    }

    func disconnect() {
        control?.send(.bye)
        control?.close()
        control = nil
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
    }

    private func handle(_ message: ControlMessage) {
        switch message {
        case let .welcome(sessionId, audioPort, _, negotiated, muted, volume):
            self.sessionId = sessionId
            codec = negotiated
            self.muted = muted
            self.volume = volume
            phase = .connected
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
            handleClose()

        default:
            break
        }
    }

    private func handleClose() {
        guard phase != .idle else { return }
        stopStreaming()
        pingTimer?.cancel()
        pingTimer = nil
        control = nil
        discovery.start()
        phase = .idle
        error = "conexão encerrada pelo PC"
    }

    func toggleMute() {
        muted.toggle()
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
        let capture = AudioCapture { [weak self] _ in
            Task { @MainActor in self?.frameCount += 1 }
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
                try capture.start(host: host, port: port, codec: codec)
                self.codec = captureCodecInUse(capture, pedido: codec)
                phase = .streaming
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
