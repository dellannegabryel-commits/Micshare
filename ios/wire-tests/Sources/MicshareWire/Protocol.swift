/// Constantes do protocolo — espelho de `pc/src-tauri/src/protocol/` e do cliente Android.
enum MicshareProtocol {
    static let discoveryPort: UInt16 = 41234
    static let audioPort: UInt16 = 41235
    static let controlPort: UInt16 = 41236

    static let sampleRate = 48_000
    static let channels: UInt8 = 1
    static let frameMs = 10
    static let frameSamples = 480
    static let codecPCM16 = "pcm16"
    /// Codec Opus: 48 kHz mono, 10 ms por pacote (`codec = 1` no header).
    static let codecOpus = "opus"
    /// Bitrate Opus do protocolo (24 kbit/s).
    static let opusBitrate = 24_000
    /// Maior pacote Opus aceito (RFC 6716: 1275 B + folga).
    static let opusMaxPacket = 1276
    static let version: UInt8 = 1
}
