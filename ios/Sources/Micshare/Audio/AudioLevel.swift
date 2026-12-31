import Foundation

/// Instantâneo do nível capturado (medido fora do caminho de render).
///
/// A escala do medidor vem do design system (`MsMeter`, gerado a partir do
/// bloco `meter` de `packages/tokens/tokens.json`): piso em -60 dBFS, teto em
/// 0 dBFS e as marcas do medidor.
struct AudioLevel: Equatable {
    /// RMS do frame em dBFS.
    var rmsDb: Float
    /// Pico do frame em dBFS.
    var peakDb: Float
    /// Frames capturados desde o início da sessão (1 frame = 10 ms).
    var frames: UInt64
    /// Instante da medição (para interpolar o marcador do anel).
    var updatedAt: Date

    static let silence = AudioLevel(rmsDb: MsMeter.floorDb, peakDb: MsMeter.floorDb,
                                    frames: 0, updatedAt: Date.distantPast)

    /// Amplitude 0...1 a partir do dBFS — é o que move o raio do anel.
    var amplitude: Float {
        let span = MsMeter.ceilingDb - MsMeter.floorDb
        guard span > 0 else { return 0 }
        return min(max((rmsDb - MsMeter.floorDb) / span, 0), 1)
    }

    /// dBFS a partir de uma amplitude linear (0...1), com o piso do medidor.
    static func db(_ amplitude: Float) -> Float {
        guard amplitude > 0 else { return MsMeter.floorDb }
        let value = 20 * log10(Double(amplitude))
        return max(MsMeter.floorDb, min(MsMeter.ceilingDb, Float(value)))
    }

    /// RMS e pico de um frame PCM s16le mono.
    static func measure(pcm: [Int16]) -> (rms: Float, peak: Float) {
        guard !pcm.isEmpty else { return (MsMeter.floorDb, MsMeter.floorDb) }
        var soma: Double = 0
        var pico: Double = 0
        for amostra in pcm {
            let valor = Double(amostra) / 32_768.0
            soma += valor * valor
            let absoluto = valor < 0 ? -valor : valor
            if absoluto > pico { pico = absoluto }
        }
        let rms = (soma / Double(pcm.count)).squareRoot()
        return (db(Float(rms)), db(Float(pico)))
    }
}
