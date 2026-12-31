import Foundation
import MicshareWire

/// Probe de codec do iOS: cria o encoder Opus nativo e codifica 50 frames de
/// senoide sintética, exigindo mono + exatamente 10 ms em todos.
///
/// Deliberadamente **sem** `AVAudioSession`, sem tocar no microfone e sem
/// `requestRecordPermission`: se o probe dependesse do microfone, um app sem
/// permissão negaria o codec para sempre. O que se quer provar aqui é a
/// existência e o comportamento do codificador, não o caminho de captura.
///
/// Resultado cacheado em `UserDefaults` por `(osVersion, appVersion)`; um novo
/// OS ou build invalida sozinho. A stream revalida pacote a pacote (ver
/// `AudioCapture`), então um cache obsoleto custa meio segundo de áudio e não
/// uma sessão muda.
enum CodecProbe {

    private static let keyCache = "micshare.opus.probe"
    private static let keyCacheId = "micshare.opus.probe.id"

    private static var currentCacheId: String {
        let sistema = ProcessInfo.processInfo.operatingSystemVersionString
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "\(sistema)|\(app)"
    }

    /// Roda o probe (bloqueante; chame fora da main thread).
    static func run() -> CodecProof {
        let cacheId = currentCacheId
        let defaults = UserDefaults.standard
        if defaults.string(forKey: keyCacheId) == cacheId,
           let cached = defaults.string(forKey: keyCache) {
            return .proven(detail: "cache: \(cached)")
        }

        let resultado = atual()
        switch resultado {
        case let .proven(detail):
            defaults.set(cacheId, forKey: keyCacheId)
            defaults.set(detail, forKey: keyCache)
        case let .notProven(reason):
            defaults.set(cacheId, forKey: keyCacheId)
            defaults.set("", forKey: keyCache)
            NSLog("[codec] opus indisponível: %@", reason)
        }
        return resultado
    }

    private static func atual() -> CodecProof {
        let encoder: OpusEncoder
        do {
            encoder = try OpusEncoder(
                sampleRate: Double(MicshareProtocol.sampleRate),
                channels: Int(MicshareProtocol.channels),
                bitrate: MicshareProtocol.opusBitrate
            )
        } catch {
            return .notProven(reason: "sem encoder opus nativo: \(error.localizedDescription)")
        }

        let frames = 50
        var packets: [Data] = []
        packets.reserveCapacity(frames)
        let started = Date()

        for frame in 0..<frames {
            var pcm = [Int16](repeating: 0, count: Int(MicshareProtocol.frameSamples))
            for i in 0..<pcm.count {
                let t = Double(frame * Int(MicshareProtocol.frameSamples) + i)
                    / Double(MicshareProtocol.sampleRate)
                pcm[i] = Int16(12_000.0 * sin(2.0 * .pi * 1_000.0 * t))
            }
            do {
                packets.append(try encoder.encode(pcm))
            } catch {
                return .notProven(reason: "encode falhou no frame \(packets.count): \(error.localizedDescription)")
            }
            if Date().timeIntervalSince(started) > 1.5 {
                return CodecPlanner.judge(packets, framesExpected: frames, dentroDoBudget: false)
            }
        }
        return CodecPlanner.judge(packets, framesExpected: frames)
    }
}
