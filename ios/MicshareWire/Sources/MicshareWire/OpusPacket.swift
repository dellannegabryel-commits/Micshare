import Foundation

/// Leitura do cabeçalho (TOC) de um pacote Opus — RFC 6716 §3.1.
///
/// O primeiro byte do pacote carrega `config` (5 bits), `estéreo` (1 bit) e
/// `code` (2 bits, número de frames). É o único jeito de conferir a duração de
/// um pacote antes de decodificar, e o gate do codec depende disso: um pacote
/// que não dura 10 ms não pode entrar no pipeline do PC, que conta 480 amostras
/// por frame.
///
/// Foundation-only de propósito: vive no pacote de wire para ser testado no
/// Linux, sem AVFoundation e sem Mac. Espelho de `OpusPacket.kt` (Android) e
/// da tabela do `protocol/audio.rs` (PC).
public enum OpusPacket {

    /// Duração de cada config em unidades de 1/8 ms (2.5 ms = 20).
    /// `-1` marca os configs reservados (28...31).
    private static let frameEighths: [Int] = [
        // 0-3: narrowband
        80, 160, 320, 480,
        // 4-7: mediumband
        80, 160, 320, 480,
        // 8-11: wideband
        80, 160, 320, 480,
        // 12-13: super-wideband
        80, 160,
        // 14-15: fullband (hybrid)
        80, 160,
        // 16-19: CELT narrowband
        20, 40, 80, 160,
        // 20-23: CELT wideband
        20, 40, 80, 160,
        // 24-27: CELT super-wideband
        20, 40, 80, 160,
        // 28-31: reservados
        -1, -1, -1, -1,
    ]

    /// Número de frames do pacote, ou `nil` se não for verificável.
    ///
    /// `code == 3` traz a contagem num octeto extra; o gate recusa — um pacote
    /// agregado nunca é o que uma codificação de 10 ms produz, e aceitá-lo
    /// abriria porta para durações que não podemos conferir.
    public static func frameCount(_ packet: Data, offset: Int = 0) -> Int? {
        guard offset >= 0, offset < packet.count else { return nil }
        let toc = Int(packet[packet.startIndex + offset])
        switch toc & 0x03 {
        case 0: return 1
        case 1, 2: return 2
        default: return nil
        }
    }

    /// `true` se o bit de estéreo está desligado.
    public static func isMono(_ packet: Data, offset: Int = 0) -> Bool {
        guard offset >= 0, offset < packet.count else { return false }
        let toc = Int(packet[packet.startIndex + offset])
        return (toc >> 2) & 1 == 0
    }

    /// Amostras por canal que o pacote representa, ou `nil` se o TOC for
    /// inválido/reservado.
    public static func samples(_ packet: Data, offset: Int = 0, sampleRate: Int = 48_000) -> Int? {
        guard offset >= 0, offset < packet.count else { return nil }
        let toc = Int(packet[packet.startIndex + offset])
        let config = toc >> 3
        guard config < frameEighths.count else { return nil }
        let eighths = frameEighths[config]
        guard eighths >= 0, let frames = frameCount(packet, offset: offset) else { return nil }
        // (frames * oitavos * rate) / 8000, tudo em inteiro.
        return frames * eighths * sampleRate / 8_000
    }

    /// `true` se o pacote é exatamente um frame mono de 10 ms — o que o PC aceita.
    public static func isTenMsMono(_ packet: Data, offset: Int = 0, sampleRate: Int = 48_000) -> Bool {
        isMono(packet, offset: offset) && samples(packet, offset: offset, sampleRate: sampleRate) == 480
    }

    /// TOC sintético para testes: config + estéreo + code de frames.
    public static func toc(config: Int, stereo: Bool = false, code: Int = 0) -> UInt8 {
        UInt8((config << 3) | (stereo ? 4 : 0) | (code & 3))
    }
}

/// Plano de codec do cliente: o que o usuário pode escolher deriva do que foi
/// **comprovado**, não do que a API promete. Espelho de `CodecPlanner.kt`.
public enum CodecProof: Equatable, Sendable {
    case proven(detail: String)
    case notProven(reason: String)
}

public enum CodecPlanner {

    /// Codecs listáveis no seletor: PCM sempre; Opus só com prova.
    public static func availableCodecs(_ proof: CodecProof) -> [String] {
        switch proof {
        case .proven: return [MicshareProtocol.codecPCM16, MicshareProtocol.codecOpus]
        case .notProven: return [MicshareProtocol.codecPCM16]
        }
    }

    /// Lista que vai em `hello.codecs` (o PC só concede o que está aqui).
    public static func helloCodecs(_ proof: CodecProof) -> [String] {
        availableCodecs(proof)
    }

    /// Converte a escolha em pedido; desconhecido ou não comprovado vira PCM.
    public static func planFor(requested: String, proof: CodecProof) -> String {
        availableCodecs(proof).contains(requested) ? requested : MicshareProtocol.codecPCM16
    }

    /// Rótulo para a UI. Codec desconhecido aparece cru: mentir esconde bug.
    public static func label(_ codec: String) -> String {
        switch codec {
        case MicshareProtocol.codecOpus: return "Opus 24 kbit/s"
        case MicshareProtocol.codecPCM16: return "PCM s16le"
        default: return codec
        }
    }

    /// Por que Opus não aparece (`nil` quando está disponível).
    public static func unavailableReason(_ proof: CodecProof) -> String? {
        if case let .notProven(reason) = proof { return reason }
        return nil
    }

    /// Julga os pacotes produzidos pelo probe. Regra separada do AVFoundation
    /// para ser testável na JVM... aqui, no Linux.
    public static func judge(
        _ packets: [Data],
        framesExpected: Int = 50,
        sampleRate: Int = 48_000,
        dentroDoBudget: Bool = true
    ) -> CodecProof {
        guard dentroDoBudget else { return .notProven(reason: "probe estourou o budget de tempo") }
        guard packets.count >= framesExpected else {
            return .notProven(reason: "encoder produziu \(packets.count)/\(framesExpected) pacotes")
        }
        for (index, packet) in packets.enumerated() {
            guard !packet.isEmpty, packet.count <= 1276 else {
                return .notProven(reason: "pacote \(index) com tamanho impossível: \(packet.count)")
            }
            guard OpusPacket.isTenMsMono(packet, sampleRate: sampleRate) else {
                let toc = packet.first ?? 0
                return .notProven(reason: "pacote \(index) não é 10 ms mono (TOC 0x\(String(toc, radix: 16)))")
            }
        }
        let media = packets.reduce(0) { $0 + $1.count } / packets.count
        guard (8...120).contains(media) else {
            return .notProven(reason: "tamanho médio fora do bitrate alvo: \(media) B")
        }
        return .proven(detail: "\(packets.count)/\(framesExpected) pacotes, média \(media)B")
    }
}
