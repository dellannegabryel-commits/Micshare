import SwiftUI

// GERADO POR packages/tokens/build-tokens.mjs — NÃO EDITE À MÃO.
// Fonte: packages/tokens/tokens.json (tokens.json).
// Regere com: node packages/tokens/build-tokens.mjs

/// Cores do design system "Estúdio Acústico Analógico-Digital".
enum MsColor {
    static let bg = Color(.sRGB, red: 0.0549, green: 0.0627, blue: 0.0588, opacity: 1.0)
    static let bgDeep = Color(.sRGB, red: 0.0314, green: 0.0353, blue: 0.0392, opacity: 1.0)
    static let surface = Color(.sRGB, red: 0.0863, green: 0.098, blue: 0.0941, opacity: 1.0)
    static let surfaceRaised = Color(.sRGB, red: 0.1176, green: 0.1333, blue: 0.1255, opacity: 1.0)
    static let surfaceSunken = Color(.sRGB, red: 0.0431, green: 0.051, blue: 0.0471, opacity: 1.0)
    static let border = Color(.sRGB, red: 0.9216, green: 0.9098, blue: 0.8784, opacity: 0.09)
    static let borderStrong = Color(.sRGB, red: 0.9216, green: 0.9098, blue: 0.8784, opacity: 0.16)
    static let text = Color(.sRGB, red: 0.9216, green: 0.9098, blue: 0.8784, opacity: 1.0)
    static let textDim = Color(.sRGB, red: 0.6039, green: 0.5882, blue: 0.549, opacity: 1.0)
    static let textFaint = Color(.sRGB, red: 0.4157, green: 0.4, blue: 0.3686, opacity: 1.0)
    static let copper = Color(.sRGB, red: 0.8784, green: 0.4784, blue: 0.2196, opacity: 1.0)
    static let copperInk = Color(.sRGB, red: 0.8784, green: 0.4784, blue: 0.2196, opacity: 0.14)
    static let sage = Color(.sRGB, red: 0.4353, green: 0.6392, blue: 0.5216, opacity: 1.0)
    static let sageInk = Color(.sRGB, red: 0.4353, green: 0.6392, blue: 0.5216, opacity: 0.14)
    static let red = Color(.sRGB, red: 0.7882, green: 0.2902, blue: 0.2196, opacity: 1.0)
    static let redInk = Color(.sRGB, red: 0.7882, green: 0.2902, blue: 0.2196, opacity: 0.14)
    static let scrim = Color(.sRGB, red: 0.0235, green: 0.0275, blue: 0.0275, opacity: 0.72)
}

/// Escala de espaçamento (multiplos de 4).
enum MsSpace {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32
    static let s10: CGFloat = 40
}

/// Raios de canto.
enum MsRadius {
    static let xs: CGFloat = 3
    static let sm: CGFloat = 6
    static let md: CGFloat = 10
    static let lg: CGFloat = 14
    static let pill: CGFloat = 999
}

/// Escala do medidor de nível (espelha a medição do pacote de áudio).
enum MsMeter {
    static let floorDb: Float = -60
    static let ceilingDb: Float = 0
    static let marksDb: [Float] = [-18, -12, -6, -3, 0]
}

/// Tipografia: sans na UI, monoespaçada nos números.
enum MsType {
    static let sans = Font.system(size: 13)
    static let mono = Font.system(size: 12, design: .monospaced)
    static let micro = Font.system(size: 11, weight: .regular, design: .default)
    static let label = Font.system(size: 11, weight: .medium, design: .default)
    static let small = Font.system(size: 12, weight: .regular, design: .monospaced)
    static let body = Font.system(size: 13, weight: .regular, design: .default)
    static let title = Font.system(size: 15, weight: .semibold, design: .default)
    static let display = Font.system(size: 20, weight: .semibold, design: .default)
    static let hero = Font.system(size: 28, weight: .semibold, design: .default)
}

/// Números que precisam alinhamento vertical (ms, jitter, sequência, portas).
extension View {
    /// Alinha os dígitos como em instrumento de medição (tabular).
    func msData() -> some View {
        fontDesign(.monospaced)
    }
}
