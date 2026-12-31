import MicshareWire
import SwiftUI

/// Painel da sessão ativa: status do PC, mute/volume e estatísticas.
struct SessionView: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        VStack(spacing: 16) {
            card {
                HStack {
                    Text(session.server?.name ?? "PC").font(.headline)
                    Spacer()
                    Text(session.phase.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
                statRow
                if let host = session.server?.host {
                    Text("\(host):\(session.server?.ctrlPort ?? 0)")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                }
                Button(role: .destructive) {
                    session.disconnect()
                } label: {
                    Text("Desconectar").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }

            card {
                Text("Controles de áudio").font(.headline)
                HStack {
                    Image(systemName: session.muted ? "mic.slash.fill" : "mic.fill")
                        .foregroundStyle(session.muted ? .red : .green)
                        .frame(width: 36, height: 36)
                        .background((session.muted ? Color.red : Color.green).opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 6) {
                    Text("Codec").font(.subheadline.weight(.medium))
                    Picker("Codec", selection: Binding(
                        get: { session.codecChoice },
                        set: { session.setCodec($0) }
                    )) {
                        // Só o que o probe comprovou: sem prova, Opus não existe
                        // na lista — não é uma opção desabilitada.
                        ForEach(session.codecOptions, id: \.self) { opcao in
                            Text(CodecPlanner.label(opcao)).tag(opcao)
                        }
                    }
                    .pickerStyle(.segmented)
                    if let motivo = session.codecUnavailableReason {
                        Text("Opus indisponível: \(motivo)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading) {
                        Text(session.muted ? "Microfone mutado" : "Microfone ativo")
                            .font(.subheadline.weight(.medium))
                        Text(session.muted ? "Frames enviados com a flag de mute" : "Transmitindo áudio para o PC")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { session.muted },
                        set: { _ in session.toggleMute() }
                    ))
                    .labelsHidden()
                    .tint(.red)
                }
                HStack {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                    Text("Volume").font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int(session.volume * 100))%")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { session.volume },
                    set: { session.setVolume($0) }
                ), in: 0...4, step: 0.1)
                .tint(.blue)
            }

            card {
                Text("Estatísticas").font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    stat(title: "Perda", value: String(format: "%.1f%%", session.stats.lossPct))
                    stat(title: "Buffer", value: "\(session.stats.bufferMs) ms")
                    stat(title: "FPS", value: "\(session.framesPerSecond)")
                    stat(title: "Latência", value: String(format: "%.1f ms", session.stats.latencyMs))
                    stat(title: "p95", value: String(format: "%.1f ms", session.stats.latencyP95Ms))
                    stat(title: "Lacunas", value: "\(session.stats.seqGaps)")
                }
            }
        }
    }

    private var statRow: some View {
        HStack(spacing: 8) {
            stat(title: "Sessão", value: session.sessionId ?? "—")
            stat(title: "Codec", value: session.codec ?? "—")
            stat(title: "Alvo", value: "150 ms")
        }
    }

    private func stat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.weight(.semibold).monospaced())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}
