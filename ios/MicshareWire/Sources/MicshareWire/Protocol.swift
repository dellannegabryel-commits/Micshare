/// Constantes do protocolo — espelho de `pc/src-tauri/src/protocol/` e do cliente Android.
public enum MicshareProtocol {
    public static let discoveryPort: UInt16 = 41234
    public static let audioPort: UInt16 = 41235
    public static let controlPort: UInt16 = 41236

    public static let sampleRate = 48_000
    public static let channels: UInt8 = 1
    public static let frameMs = 10
    public static let frameSamples = 480
    public static let codecPCM16 = "pcm16"
    /// Codec Opus: 48 kHz mono, 10 ms por pacote (`codec = 1` no header).
    public static let codecOpus = "opus"
    /// Bitrate Opus do protocolo (24 kbit/s).
    public static let opusBitrate = 24_000
    /// Maior pacote Opus aceito (RFC 6716: 1275 B + folga).
    public static let opusMaxPacket = 1276
    public static let version: UInt8 = 1
}
