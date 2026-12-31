import Foundation
import SwiftUI

/// Anel reativo do "Transmissor de Bolso".
///
/// Duas leituras no mesmo desenho:
/// - o **raio** da onda segue o RMS capturado (a medição é real, vem do
///   frame PCM do `AudioCapture`);
/// - as **100 marcas** da borda são o frame de 10 ms — uma marca por frame,
///   uma volta por segundo. A marca em cobre diz onde o pacote está.
///
/// O marcador é interpolado entre medições (a UI recebe o nível a 25 Hz, o
/// áudio corre a 100 fps) assumindo a cadência de 10 ms do protocolo.
struct LevelRing: View {
    let level: AudioLevel
    /// `true` quando o áudio está realmente no ar.
    let live: Bool

    /// Frames por segundo do protocolo (10 ms por frame).
    private let framesPorSegundo = 100.0
    /// Marcas na borda: uma por frame de 10 ms (uma volta por segundo).
    private let marcas = 100

    var body: some View {
        ZStack {
            TimelineView(.animation) { contexto in
                Canvas { ctx, size in
                    let centro = CGPoint(x: size.width / 2, y: size.height / 2)
                    let raio = min(size.width, size.height) / 2 - MsSpace.s3
                    let desenho = formas(centro: centro, raio: raio,
                                        frames: framesEm(contexto.date))
                    ctx.stroke(desenho.fundo, with: .color(MsColor.border), lineWidth: 1)
                    ctx.stroke(desenho.ticks, with: .color(MsColor.borderStrong), lineWidth: 1)
                    ctx.fill(desenho.disco, with: .color(MsColor.surfaceSunken))
                    ctx.stroke(desenho.onda,
                               with: .color(live ? MsColor.copper : MsColor.textFaint),
                               lineWidth: 2)
                    if let marca = desenho.marca {
                        ctx.stroke(marca, with: .color(MsColor.copper), lineWidth: 2)
                    }
                }
            }

            VStack(spacing: MsSpace.s1) {
                Text(leitura)
                    .font(MsType.display)
                    .foregroundStyle(corLeitura)
                    .msData()
                Text("dBFS · 10 ms")
                    .font(MsType.micro)
                    .foregroundStyle(MsColor.textFaint)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nível do microfone")
        .accessibilityValue(leitura)
    }

    /// Leitura honesta: sem áudio no ar, não há número.
    private var leitura: String {
        live ? "\(Int(level.rmsDb.rounded())) dBFS" : "— dBFS"
    }

    /// Cor da leitura conforme as marcas do medidor (`MsMeter`): no teto é
    /// clip (vermelho), na marca abaixo do teto é atenção (cobre).
    private var corLeitura: Color {
        let marcas = MsMeter.marksDb
        guard let teto = marcas.last else { return MsColor.text }
        if level.rmsDb >= teto { return MsColor.red }
        if level.rmsDb >= (marcas.count > 1 ? marcas[marcas.count - 2] : teto) {
            return MsColor.copper
        }
        return live ? MsColor.text : MsColor.textFaint
    }

    /// Frame estimado agora: o último medido mais o que passou desde então.
    private func framesEm(_ agora: Date) -> Double {
        guard live else { return 0 }
        let decorrido = agora.timeIntervalSince(level.updatedAt)
        let extra = max(0, decorrido) * framesPorSegundo
        return Double(level.frames) + extra
    }

    /// Traços do anel: calculado fora do contexto, desenhado no `Canvas`.
    private func formas(centro: CGPoint, raio: CGFloat, frames: Double)
        -> (fundo: Path, ticks: Path, disco: Path, onda: Path, marca: Path?) {
        let passo = 2 * Double.pi / Double(marcas)

        // Anel de fundo.
        var fundo = Path()
        fundo.addArc(center: centro, radius: raio, startAngle: .zero,
                      endAngle: .degrees(360), clockwise: false)

        // Marcas de 10 ms.
        var ticks = Path()
        for i in 0..<marcas {
            let ang = passo * Double(i)
            let dentro = CGPoint(x: centro.x + cos(ang) * (raio - 4), y: centro.y + sin(ang) * (raio - 4))
            let fora = CGPoint(x: centro.x + cos(ang) * raio, y: centro.y + sin(ang) * raio)
            ticks.move(to: dentro)
            ticks.addLine(to: fora)
        }

        // Disco interno (a onda nasce sobre ele).
        var disco = Path()
        disco.addArc(center: centro, radius: raio * 0.58, startAngle: .zero,
                     endAngle: .degrees(360), clockwise: false)

        // Onda: raio modulado pelo RMS, girando no compasso do frame.
        let amp = live ? level.amplitude : 0
        let fase = frames * 0.11
        var onda = Path()
        let passos = 96
        for i in 0...passos {
            let ang = 2 * Double.pi * Double(i) / Double(passos)
            let modulacao = 0.62
                + 0.13 * amp * sin(3 * ang + fase)
                + 0.07 * amp * sin(5 * ang - fase * 0.6)
            let r = raio * modulacao
            let ponto = CGPoint(x: centro.x + cos(ang) * r, y: centro.y + sin(ang) * r)
            if i == 0 { onda.move(to: ponto) } else { onda.addLine(to: ponto) }
        }

        // Marca do frame atual (cobre).
        var marca: Path?
        if live {
            let ativo = Int(frames.truncatingRemainder(dividingBy: Double(marcas)))
            let ang = passo * Double(ativo)
            let dentro = CGPoint(x: centro.x + cos(ang) * (raio - 11), y: centro.y + sin(ang) * (raio - 11))
            let fora = CGPoint(x: centro.x + cos(ang) * (raio + 2), y: centro.y + sin(ang) * (raio + 2))
            var caminho = Path()
            caminho.move(to: dentro)
            caminho.addLine(to: fora)
            marca = caminho
        }

        return (fundo, ticks, disco, onda, marca)
    }
}
