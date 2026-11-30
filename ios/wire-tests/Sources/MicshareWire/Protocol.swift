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
    static let version: UInt8 = 1
}
