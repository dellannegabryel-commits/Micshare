import Foundation
import MicshareWire
import SwiftUI

/// Gaveta inferior do "Transmissor de Bolso": o console.
///
/// Fechada, mostra uma linha de resumo (ganho, efeitos, codec). Aberta,
/// revela o painel: ganho, entrada de áudio, efeitos do sistema, tela acesa,
/// codec, PCs na rede, métricas e as ações de link.
///
/// O fundo é `Material` do SwiftUI (blur real do UIKit por baixo) com um
/// véu quente por cima — o console é de onde se olha, não um cartão solto.
struct ConsoleSheet: View {
    @EnvironmentObject private var session: SessionController
    @EnvironmentObject private var keepAwake: KeepAwake
    @Binding var expanded: Bool
    @Binding var selectedServer: DiscoveredServer?
    @ObservedObject var input: AudioInput
    /// Altura máxima do painel aberto (metade da tela: o console não engole
    /// o palco).
    let alturaMax: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            handle
            if expanded {
                painel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fundo)
        .overlay(alignment: .top) {
            Rectangle().fill(MsColor.border).frame(height: 1)
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: expanded)
    }

    // MARK: - Cabeçalho da gaveta

    private var handle: some View {
        VStack(spacing: MsSpace.s2) {
            Rectangle()
                .fill(MsColor.borderStrong)
                .frame(width: 36, height: 4)
                .clipShape(Capsule())
                .padding(.top, MsSpace.s2)

            HStack(spacing: MsSpace.s3) {
                Text("CONSOLE")
                    .font(MsType.label)
                    .foregroundStyle(MsColor.text)
                Text(resumo)
                    .font(MsType.small)
                    .foregroundStyle(MsColor.textFaint)
                    .lineLimit(1)
                Spacer(minLength: MsSpace.s2)
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                        .font(MsType.label)
                        .foregroundStyle(MsColor.textDim)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Fechar o console" : "Abrir o console")
            }
            .padding(.horizontal, MsSpace.s4)
            .padding(.bottom, MsSpace.s3)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { gesto in
                    withAnimation { expanded = expanded ? gesto.translation.height > 0 : gesto.translation.height < 0 }
                }
        )
    }

    /// Resumo de uma linha quando a gaveta está fechada.
    private var resumo: String {
        var partes: [String] = ["GANHO \(Int(session.volume * 100))%"]
        partes.append(input.effectsEnabled ? "VOZ" : "CRU")
        if keepAwake.enabled { partes.append("ACESSO") }
        partes.append(session.codec ?? "—")
        return partes.joined(separator: " · ")
    }

    // MARK: - Painel

    private var painel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MsSpace.s5) {
                ganho
                entrada
                efeitos
                codec
                if session.phase == .idle { pcs }
                metricas
                acoes
            }
            .padding(.horizontal, MsSpace.s4)
            .padding(.bottom, MsSpace.s5)
        }
        .frame(maxHeight: alturaMax)
        .onAppear { input.refresh() }
    }

    private var ganho: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            linha("GANHO", "\(Int(session.volume * 100))%")
            Slider(value: Binding(
                get: { session.volume },
                set: { session.setVolume($0) }
            ), in: 0...4, step: 0.01)
            .tint(MsColor.copper)
            Text("O ganho é aplicado no PC — o PC é o mixer.")
                .font(MsType.micro)
                .foregroundStyle(MsColor.textFaint)
        }
    }

    private var entrada: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            linha("ENTRADA", input.activeInput)
            Picker("Entrada", selection: Binding(
                get: { input.preferredPortUID ?? "" },
                set: { input.select(portUID: $0.isEmpty ? nil : $0) }
            )) {
                Text("Padrão do sistema").tag("")
                ForEach(input.inputs, id: \.uid) { porta in
                    Text(porta.portName).tag(porta.uid)
                }
            }
            .pickerStyle(.menu)
            .tint(MsColor.text)
            .font(MsType.body)
        }
    }

    private var efeitos: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            Toggle(isOn: Binding(
                get: { input.effectsEnabled },
                set: { input.setEffects($0) }
            )) {
                Text("Voz do sistema (AEC/NS)")
                    .font(MsType.body)
                    .foregroundStyle(MsColor.text)
            }
            .tint(MsColor.copper)
            Text(input.effectsEnabled
                 ? "Modo voz: o iOS cancela eco e ruído. Em fone Bluetooth o processamento é do HFP."
                 : "Modo cru: sinal sem processamento e sem AGC.")
                .font(MsType.micro)
                .foregroundStyle(MsColor.textFaint)
            if let erro = input.lastError {
                Text(erro).font(MsType.micro).foregroundStyle(MsColor.red)
            }
        }
    }

    private var codec: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            linha("CODEC", session.codec ?? "—")
            Picker("Codec", selection: Binding(
                get: { session.codecChoice },
                set: { session.setCodec($0) }
            )) {
                // Só o que o probe comprovou neste aparelho.
                ForEach(session.codecOptions, id: \.self) { opcao in
                    Text(CodecPlanner.label(opcao)).tag(opcao)
                }
            }
            .pickerStyle(.segmented)
            if let motivo = session.codecUnavailableReason {
                Text("Opus indisponível: \(motivo)")
                    .font(MsType.micro)
                    .foregroundStyle(MsColor.textFaint)
            }
        }
    }

    private var pcs: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            HStack {
                Text("PCs NA REDE")
                    .font(MsType.label)
                    .foregroundStyle(MsColor.text)
                Spacer()
                Button {
                    session.discovery.refresh()
                    MsHaptics.play(.light)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(MsType.label)
                        .foregroundStyle(MsColor.textDim)
                }
                .buttonStyle(.plain)
            }
            if session.discovery.servers.isEmpty {
                Text("Procurando o beacon :\(MicshareProtocol.discoveryPort)…")
                    .font(MsType.body)
                    .foregroundStyle(MsColor.textFaint)
            } else {
                ForEach(session.discovery.servers) { servidor in
                    Button {
                        selectedServer = servidor
                        session.connect(to: servidor)
                    } label: {
                        HStack(spacing: MsSpace.s2) {
                            Image(systemName: "desktopcomputer")
                                .font(MsType.body)
                                .foregroundStyle(MsColor.copper)
                            Text(servidor.name)
                                .font(MsType.body)
                                .foregroundStyle(MsColor.text)
                            Spacer()
                            Text("\(servidor.host):\(servidor.ctrlPort)")
                                .font(MsType.small)
                                .foregroundStyle(MsColor.textFaint)
                                .msData()
                        }
                        .padding(.vertical, MsSpace.s1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var metricas: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            Text("MÉTRICAS DO PC")
                .font(MsType.label)
                .foregroundStyle(MsColor.text)
            HStack(spacing: MsSpace.s4) {
                metrica("PERDA", String(format: "%.1f%%", session.stats.lossPct),
                        session.stats.lossPct > 5 ? MsColor.red : MsColor.textDim)
                metrica("BUFFER", "\(session.stats.bufferMs) ms", MsColor.textDim)
                metrica("LATÊNCIA", String(format: "%.1f ms", session.stats.latencyMs), MsColor.textDim)
            }
            HStack(spacing: MsSpace.s4) {
                metrica("P95", String(format: "%.1f ms", session.stats.latencyP95Ms), MsColor.textDim)
                metrica("LACUNAS", "\(session.stats.seqGaps)", MsColor.textDim)
                metrica("FPS", "\(session.framesPerSecond)", MsColor.textDim)
            }
        }
    }

    private var acoes: some View {
        VStack(alignment: .leading, spacing: MsSpace.s2) {
            if session.controlLink.isDown {
                Button {
                    session.reconnect()
                } label: {
                    Text("RECONECTAR O CONTROLE")
                        .font(MsType.label)
                        .foregroundStyle(MsColor.bgDeep)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, MsSpace.s3)
                        .background(MsColor.copper, in: RoundedRectangle(cornerRadius: MsRadius.md, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if session.phase != .idle {
                Button {
                    session.disconnect()
                } label: {
                    Text("DESCONECTAR")
                        .font(MsType.label)
                        .foregroundStyle(MsColor.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, MsSpace.s3)
                        .background(MsColor.redInk, in: RoundedRectangle(cornerRadius: MsRadius.md, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Peças

    private var fundo: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().fill(MsColor.bg.opacity(0.72))
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func linha(_ titulo: String, _ valor: String) -> some View {
        HStack {
            Text(titulo)
                .font(MsType.label)
                .foregroundStyle(MsColor.text)
            Spacer()
            Text(valor)
                .font(MsType.small)
                .foregroundStyle(MsColor.textDim)
                .msData()
        }
    }

    private func metrica(_ titulo: String, _ valor: String, _ cor: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(valor)
                .font(MsType.small)
                .foregroundStyle(cor)
                .msData()
            Text(titulo)
                .font(MsType.micro)
                .foregroundStyle(MsColor.textFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
