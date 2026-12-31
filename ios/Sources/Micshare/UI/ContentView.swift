import Foundation
import MicshareWire
import SwiftUI

/// "Transmissor de Bolso": uma tela só.
///
/// Cabeçalho com o estado da descoberta e dos dois links (controle WS e
/// áudio UDP), o anel reativo do nível de áudio, o botão grande de live e a
/// gaveta inferior (console) com o painel de ajustes.
struct ContentView: View {
    @EnvironmentObject private var session: SessionController
    @State private var consoleAberto = false
    @State private var servidorSelecionado: DiscoveredServer?

    var body: some View {
        ZStack {
            MsColor.bg.ignoresSafeArea()
            GeometryReader { geo in
                VStack(spacing: 0) {
                    cabecalho
                    if let aviso = avisoParcial {
                        faixaAviso(aviso)
                    }
                    palco.frame(maxHeight: .infinity)
                    ConsoleSheet(expanded: $consoleAberto,
                                 selectedServer: $servidorSelecionado,
                                 input: session.audioInput,
                                 alturaMax: geo.size.height * 0.55)
                }
            }
        }
        .preferredColorScheme(.dark)
        // Retorno tátil: a subida do link é uma confirmação, a queda é um
        // alarme — impacts para o botão, notificações para o link.
        .onChange(of: session.phase) { _, novo in
            if novo == .streaming { MsHaptics.play(.success) }
        }
        .onChange(of: session.controlLink) { _, novo in
            if novo.isDown { MsHaptics.play(.failure) }
        }
        .onChange(of: session.audioLink) { _, novo in
            if novo.isDown { MsHaptics.play(.warning) }
        }
    }

    // MARK: - Cabeçalho

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            HStack(alignment: .firstTextBaseline, spacing: MsSpace.s2) {
                Text("MICSHARE")
                    .font(MsType.label)
                    .foregroundStyle(MsColor.text)
                Text("TRANSMISSOR DE BOLSO")
                    .font(MsType.micro)
                    .foregroundStyle(MsColor.textFaint)
                Spacer(minLength: MsSpace.s2)
                Text(session.phase.label.uppercased())
                    .font(MsType.micro)
                    .foregroundStyle(corFase)
                    .msData()
            }

            HStack(spacing: MsSpace.s4) {
                Chip(rotulo: "BEACON", porta: MicshareProtocol.discoveryPort,
                     valor: session.discovery.scanning ? "\(session.discovery.servers.count) PC" : "PARADO",
                     cor: session.discovery.scanning ? MsColor.sage : MsColor.textFaint)
                Spacer(minLength: 0)
                Chip(rotulo: "LAT", porta: nil,
                     valor: session.stats.latencyMs > 0 ? "\(Int(session.stats.latencyMs)) ms" : "—",
                     cor: MsColor.textDim)
            }

            HStack(spacing: MsSpace.s4) {
                Chip(rotulo: "CTRL", porta: MicshareProtocol.controlPort,
                     valor: session.controlLink.label, cor: cor(session.controlLink))
                Chip(rotulo: "ÁUDIO", porta: MicshareProtocol.audioPort,
                     valor: session.audioLink.label, cor: cor(session.audioLink))
                Spacer(minLength: 0)
                Chip(rotulo: "PERDA", porta: nil,
                     valor: String(format: "%.1f%%", session.stats.lossPct),
                     cor: session.stats.lossPct > 5 ? MsColor.red : MsColor.textDim)
            }

            if let erro = session.error {
                HStack(spacing: MsSpace.s2) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(MsType.micro)
                        .foregroundStyle(MsColor.red)
                    Text(erro)
                        .font(MsType.micro)
                        .foregroundStyle(MsColor.red)
                    Spacer(minLength: 0)
                    Button { session.clearError() } label: {
                        Image(systemName: "xmark")
                            .font(MsType.micro)
                            .foregroundStyle(MsColor.textDim)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, MsSpace.s4)
        .padding(.top, MsSpace.s3)
        .padding(.bottom, MsSpace.s3)
        .background(MsColor.bg)
        .overlay(alignment: .bottom) {
            Rectangle().fill(MsColor.border).frame(height: 1)
        }
    }

    private var corFase: Color {
        switch session.phase {
        case .idle: return MsColor.textFaint
        case .connecting: return MsColor.copper
        case .connected: return MsColor.sage
        case .streaming: return MsColor.copper
        }
    }

    private func cor(_ estado: LinkState) -> Color {
        switch estado {
        case .idle: return MsColor.textFaint
        case .connecting: return MsColor.copper
        case .up: return MsColor.sage
        case .down: return MsColor.red
        }
    }

    // MARK: - Estado parcial (um link cai, o outro vive)

    /// O que ainda funciona quando os dois links divergem.
    private var avisoParcial: String? {
        let controle = session.controlLink
        let audio = session.audioLink
        if controle.isDown && audio.isUp {
            return "Controle caiu (\(controle.reason ?? "sem motivo")). "
                + "O áudio continua saindo, mas o PC só aceita áudio de quem tem sessão de controle: "
                + "o mute local funciona, o ganho e as métricas não."
        }
        if controle.isUp && audio.isDown {
            return "Áudio UDP caiu (\(audio.reason ?? "sem motivo")). "
                + "O controle segue valendo — mute, ganho e métricas chegam ao PC —, "
                + "mas o PC não está recebendo som."
        }
        if controle.isDown && audio.isDown {
            return "Controle e áudio caíram. Nada chega ao PC."
        }
        return nil
    }

    private func faixaAviso(_ texto: String) -> some View {
        HStack(alignment: .top, spacing: MsSpace.s2) {
            Rectangle()
                .fill(MsColor.red)
                .frame(width: 3)
            Text(texto)
                .font(MsType.micro)
                .foregroundStyle(MsColor.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, MsSpace.s4)
        .padding(.vertical, MsSpace.s2)
        .background(MsColor.redInk)
    }

    // MARK: - Palco

    private var palco: some View {
        VStack(spacing: MsSpace.s6) {
            // O anel ocupa o que sobra: encolhe quando o console abre e
            // quando a tela é curta.
            LevelRing(level: session.level, live: session.audioNoAr)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(1, contentMode: .fit)
            LiveButton(alvo: alvo) { consoleAberto = true }
        }
        .padding(.horizontal, MsSpace.s4)
        .padding(.bottom, MsSpace.s4)
    }

    /// PC que o botão grande vai usar: o escolhido no console ou o primeiro
    /// beacon vivo.
    private var alvo: DiscoveredServer? {
        if let servidorSelecionado, session.discovery.servers.contains(servidorSelecionado) {
            return servidorSelecionado
        }
        return session.discovery.servers.first
    }
}

/// Tira de instrumentação: ponto de estado + rótulo + porta + valor.
private struct Chip: View {
    let rotulo: String
    let porta: UInt16?
    let valor: String
    let cor: Color

    var body: some View {
        HStack(spacing: MsSpace.s2) {
            Circle()
                .fill(cor)
                .frame(width: 6, height: 6)
            Text(rotulo)
                .font(MsType.micro)
                .foregroundStyle(MsColor.textFaint)
            if let porta {
                Text(":\(porta)")
                    .font(MsType.small)
                    .foregroundStyle(MsColor.textDim)
                    .msData()
            }
            Text(valor)
                .font(MsType.small)
                .foregroundStyle(cor)
                .msData()
        }
    }
}

/// Botão grande do live: liga/desliga a transmissão e muta.
private struct LiveButton: View {
    @EnvironmentObject private var session: SessionController
    let alvo: DiscoveredServer?
    let abrirConsole: () -> Void

    var body: some View {
        Button(action: agir) {
            VStack(spacing: MsSpace.s2) {
                Image(systemName: icone)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(corIcone)
                Text(rotulo)
                    .font(MsType.title)
                    .foregroundStyle(corTexto)
                    .multilineTextAlignment(.center)
                Text(legenda)
                    .font(MsType.micro)
                    .foregroundStyle(corLegenda)
                    .multilineTextAlignment(.center)
            }
            .frame(width: 152, height: 152)
            .background(corFundo, in: RoundedRectangle(cornerRadius: 52, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 52, style: .continuous)
                    .stroke(MsColor.borderStrong, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(desabilitado)
        .opacity(desabilitado ? 0.45 : 1)
        .accessibilityLabel(rotulo)
        .accessibilityHint(legenda)
    }

    // MARK: - Estados

    private var rotulo: String {
        switch session.phase {
        case .idle: return alvo == nil ? "PROCURANDO PC" : "GO LIVE"
        case .connecting: return "CONECTANDO"
        case .connected: return "LIGANDO"
        case .streaming: return session.muted ? "MUTED" : "GO LIVE"
        }
    }

    private var legenda: String {
        switch session.phase {
        case .idle: return alvo == nil ? "nenhum PC na rede" : "toque para transmitir"
        case .connecting: return "abrindo o controle"
        case .connected: return "subindo o áudio"
        case .streaming: return session.muted ? "toque para abrir o mic" : "toque para mutar"
        }
    }

    private var icone: String {
        switch session.phase {
        case .idle: return alvo == nil ? "antenna.radiowaves.left.and.right" : "mic.fill"
        case .connecting, .connected: return "waveform"
        case .streaming: return session.muted ? "mic.slash.fill" : "mic.fill"
        }
    }

    private var noAr: Bool { session.phase == .streaming && !session.muted }

    private var corFundo: Color {
        switch session.phase {
        case .idle: return MsColor.surfaceRaised
        case .connecting, .connected: return MsColor.surfaceRaised
        case .streaming: return session.muted ? MsColor.surfaceRaised : MsColor.copper
        }
    }

    private var corTexto: Color {
        noAr ? MsColor.bgDeep : MsColor.text
    }

    private var corIcone: Color {
        noAr ? MsColor.bgDeep : (session.phase == .streaming && session.muted ? MsColor.textDim : MsColor.text)
    }

    private var corLegenda: Color {
        noAr ? MsColor.bgDeep.opacity(0.72) : MsColor.textFaint
    }

    private var desabilitado: Bool {
        switch session.phase {
        case .idle: return false
        case .connecting, .connected: return true
        case .streaming: return false
        }
    }

    private func agir() {
        switch session.phase {
        case .idle:
            guard let alvo else {
                MsHaptics.play(.light)
                session.discovery.refresh()
                abrirConsole()
                return
            }
            MsHaptics.play(.medium)
            session.connect(to: alvo)
        case .connecting, .connected:
            break
        case .streaming:
            session.toggleMute()
            MsHaptics.play(session.muted ? .soft : .rigid)
        }
    }
}
