import Foundation

/// Header binário de 16 bytes Big-Endian + payload PCM s16le little-endian.
/// Espelho de `pc/src-tauri/src/protocol/audio.rs`.
enum AudioFrame {
    static let headerLen = 16
    static let magic: UInt16 = 0x4D53
    static let version: UInt8 = 1
    static let flagSilence: UInt8 = 0x01
    static let flagMuted: UInt8 = 0x02

    /// Monta o datagrama. `pcm` é um array de amostras Int16.
    static func encode(seq: UInt32, captureTsMs: UInt32, flags: UInt8, pcm: [Int16]) -> Data {
        var data = Data(capacity: headerLen + pcm.count * 2)
        appendBE(magic, to: &data)
        data.append(version)
        data.append(flags)
        appendBE(seq, to: &data)
        appendBE(captureTsMs, to: &data)
        appendBE(UInt16(pcm.count * 2), to: &data)
        data.append(MicshareProtocol.channels)
        data.append(0) // codec = PCM s16le
        for sample in pcm {
            appendLE(UInt16(bitPattern: sample), to: &data)
        }
        return data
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
