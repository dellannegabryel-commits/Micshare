import AVFoundation
import Foundation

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

    init(onFrame: @escaping (CapturedFrame) -> Void) {
        self.onFrame = onFrame
    }

    func start(host: String, port: UInt16) throws {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat,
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
                    let datagram = AudioFrame.encode(seq: self.sequence &+ 1,
                                                     captureTsMs: captured.captureTsMs,
                                                     flags: flags, pcm: frame)
                    self.sequence = self.sequence &+ 1
                    sender.send(datagram)
                }
            }
        }

        sender = AudioSender(host: host, port: port)
        try engine.start()
        isRunning = true
    }

    func setMuted(_ muted: Bool) { self.muted = muted }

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
