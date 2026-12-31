import AVFoundation
import Foundation
import MicshareWire

/// Um frame capturado: PCM s16le + timestamp no domínio u32 do `capture_ts`.
struct CapturedFrame {
    let pcm: [Int16]
    let captureTsMs: UInt32
}

/// Captura mono 48 kHz em frames de 10 ms (480 amostras) via AVAudioEngine.
/// O tap entrega buffers parciais → `FrameAssembler` faz o carry sem zero-fill
/// (zeros no meio do sinal causariam clique). O clock é ancorado na grade de
/// frames, não no instante de leitura, para `capture_ts` estável.
final class AudioCapture {
    private let engine = AVAudioEngine()
    private let onFrame: (CapturedFrame) -> Void
    private var assembler = FrameAssembler(frameSamples: MicshareProtocol.frameSamples)
    private var clock = CaptureClock(frameMs: Int64(MicshareProtocol.frameMs))
    private var muted = false
    private var sequence: UInt32 = 0
    private var sender: AudioSender?
    private var isRunning = false

    /// Codec em uso no ar (o `welcome` do PC é vinculante).
    private var codec = MicshareProtocol.codecPCM16
    private var encoder: OpusEncoder?

    /// Chamado quando o encoder falha no meio da stream e o app cai para PCM.
    var onCodecFallback: ((String) -> Void)?

    init(onFrame: @escaping (CapturedFrame) -> Void) {
        self.onFrame = onFrame
    }

    /// - Parameters:
    ///   - mode: modo da `AVAudioSession` — `.voiceChat` liga o cancelamento
    ///     de eco e o filtro de ruído do sistema, `.measurement` entrega o
    ///     sinal cru. É a escolha do usuário (ver `AudioInput`).
    ///   - onLink: sinal do link UDP — `(noAr, motivo)`. O áudio e o controle
    ///     são canais separados: a UI precisa saber quando este cai.
    func start(host: String, port: UInt16, codec: String = MicshareProtocol.codecPCM16,
               mode: AVAudioSession.Mode = .voiceChat,
               onLink: @escaping @Sendable (Bool, String?) -> Void) throws {
        guard !isRunning else { return }
        self.codec = codec
        if codec == MicshareProtocol.codecOpus {
            do {
                encoder = try OpusEncoder(
                    sampleRate: Double(MicshareProtocol.sampleRate),
                    channels: Int(MicshareProtocol.channels),
                    bitrate: MicshareProtocol.opusBitrate
                )
            } catch {
                // Sem encoder: PCM imediato, sem esperar o primeiro frame para
                // descobrir que o codec não existe neste iOS.
                encoder = nil
                self.codec = MicshareProtocol.codecPCM16
                onCodecFallback?(MicshareProtocol.codecPCM16)
            }
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: mode,
                                options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        try session.setPreferredSampleRate(Double(MicshareProtocol.sampleRate))
        try session.setPreferredInputNumberOfChannels(1)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw NSError(domain: "Micshare", code: 1, userInfo: [NSLocalizedDescriptionKey: "formato de entrada inválido"]) }

        let target = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                   sampleRate: Double(MicshareProtocol.sampleRate),
                                   channels: 1, interleaved: true)!
        let converter = AVAudioConverter(from: format, to: target)!
        let capacity = AVAudioFrameCount(max(4096, Int(format.sampleRate) * 2))

        input.installTap(onBus: 0, bufferSize: capacity, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity)!
            var consumed = false
            converter.convert(to: converted, error: nil) { _, outStatus in
                if consumed { outStatus.pointee = .noDataNow }
                else { outStatus.pointee = .haveData; consumed = true }
                return buffer
            }
            guard let pointer = converted.int16ChannelData else { return }
            let samples = Array(UnsafeBufferPointer(start: pointer[0], count: Int(converted.frameLength)))
            for sample in samples {
                guard let frame = self.assembler.write(sample) else { continue }
                let captured = CapturedFrame(pcm: frame, captureTsMs: self.clock.captureTs())
                self.onFrame(captured)
                if let sender = self.sender {
                    let flags = self.muted ? AudioFrame.flagMuted : 0
                    let seq = self.sequence &+ 1
                    self.sequence = self.sequence &+ 1
                    var datagram = AudioFrame.encode(seq: seq,
                                                     captureTsMs: captured.captureTsMs,
                                                     flags: flags, pcm: frame)
                    if self.codec == MicshareProtocol.codecOpus, let encoder = self.encoder {
                        if let packet = try? encoder.encode(frame),
                           OpusPacket.isTenMsMono(packet) {
                            datagram = AudioFrame.encodePayload(
                                seq: seq,
                                captureTsMs: captured.captureTsMs,
                                flags: flags,
                                codec: AudioFrame.codecOpus,
                                payload: packet
                            )
                        } else {
                            // Encoder abriu e falhou neste frame: PCM daqui em
                            // diante, sem buraco de `seq`, e o PC é avisado.
                            self.encoder = nil
                            self.codec = MicshareProtocol.codecPCM16
                            self.onCodecFallback?(MicshareProtocol.codecPCM16)
                        }
                    }
                    sender.send(datagram)
                }
            }
        }

        sender = AudioSender(
            host: host, port: port,
            onReady: { onLink(true, nil) },
            onFailure: { motivo in onLink(false, motivo) }
        )
        try engine.start()
        isRunning = true
    }

    func setMuted(_ muted: Bool) { self.muted = muted }

    /// `true` se o encoder Opus está ativo neste momento (a UI mostra o codec
    /// realmente em uso, não o pedido).
    var isUsingOpus: Bool { codec == MicshareProtocol.codecOpus && encoder != nil }

    func stop() {
        guard isRunning else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        sender = nil
        isRunning = false
    }

    deinit { stop() }
}
