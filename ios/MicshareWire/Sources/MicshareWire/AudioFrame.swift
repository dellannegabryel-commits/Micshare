import Foundation

/// Header binário de 16 bytes Big-Endian + payload (PCM s16le ou um pacote Opus).
/// Espelho de `pc/src-tauri/src/protocol/audio.rs`.
public enum AudioFrame {
    public static let headerLen = 16
    public static let magic: UInt16 = 0x4D53
    public static let version: UInt8 = 1
    public static let flagSilence: UInt8 = 0x01
    public static let flagMuted: UInt8 = 0x02

    /// Codec do payload no header.
    public static let codecPcm16: UInt8 = 0
    public static let codecOpus: UInt8 = 1

    /// Payload máximo aceito (evita estouro de MTU).
    public static let maxPayloadLen = 1472

    /// Monta o datagrama PCM. `pcm` é um array de amostras Int16.
    public static func encode(seq: UInt32, captureTsMs: UInt32, flags: UInt8, pcm: [Int16]) -> Data {
        var payload = Data(capacity: pcm.count * 2)
        for sample in pcm {
            appendLE(UInt16(bitPattern: sample), to: &payload)
        }
        return encodePayload(
            seq: seq,
            captureTsMs: captureTsMs,
            flags: flags,
            codec: codecPcm16,
            payload: payload
        )
    }

    /// Monta o datagrama com um payload já codificado (pacote Opus de 10 ms).
    ///
    /// Um datagrama carrega **um** pacote: o `seq` continua adiantando de 1 em
    /// 1 frame de 10 ms, e o jitter buffer do PC não precisa saber o que é Opus.
    public static func encodePayload(
        seq: UInt32,
        captureTsMs: UInt32,
        flags: UInt8 = 0,
        codec: UInt8,
        payload: Data
    ) -> Data {
        var data = Data(capacity: headerLen + payload.count)
        appendBE(magic, to: &data)
        data.append(version)
        data.append(flags)
        appendBE(seq, to: &data)
        appendBE(captureTsMs, to: &data)
        appendBE(UInt16(payload.count), to: &data)
        data.append(MicshareProtocol.channels)
        data.append(codec)
        data.append(payload)
        return data
    }

    /// Frame decodificado — usado pelos testes de contrato.
    public struct Decoded: Sendable {
        public var flags: UInt8
        public var seq: UInt32
        public var captureTsMs: UInt32
        public var channels: UInt8
        public var codec: UInt8
        public var payload: Data
    }

    /// Decodifica um datagrama, aplicando a mesma validação estrita do PC:
    /// magic, versão, `payload_len` contra o tamanho real, canais e codec.
    /// `nil` = datagrama fora do contrato (nunca uma queda silenciosa para PCM).
    public static func decode(_ data: Data) -> Decoded? {
        guard data.count >= headerLen else { return nil }
        let bytes = [UInt8](data)
        guard UInt16(bytes[0]) << 8 | UInt16(bytes[1]) == magic else { return nil }
        guard bytes[2] == version else { return nil }

        let payloadLen = Int(bytes[12]) << 8 | Int(bytes[13])
        guard payloadLen >= 1, payloadLen <= maxPayloadLen else { return nil }
        guard data.count == headerLen + payloadLen else { return nil }
        guard bytes[14] == MicshareProtocol.channels else { return nil }
        guard bytes[15] == codecPcm16 || bytes[15] == codecOpus else { return nil }

        return Decoded(
            flags: bytes[3],
            seq: UInt32(bytes[4]) << 24 | UInt32(bytes[5]) << 16 | UInt32(bytes[6]) << 8 | UInt32(bytes[7]),
            captureTsMs: UInt32(bytes[8]) << 24 | UInt32(bytes[9]) << 16 | UInt32(bytes[10]) << 8 | UInt32(bytes[11]),
            channels: bytes[14],
            codec: bytes[15],
            payload: Data(bytes[headerLen...])
        )
    }

    private static func appendBE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var big = value.bigEndian
        data.append(withUnsafeBytes(of: &big) { Data($0) })
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        data.append(withUnsafeBytes(of: &little) { Data($0) })
    }
}
