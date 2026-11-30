import SwiftUI

/// Tela principal — mesma estrutura do app Android: cabeçalho fixo, cards
/// translúcidos, descoberta quando ocioso, sessão quando conectado, rodapé.
struct ContentView: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let error = session.error {
                        errorCard(error)
                    }
                    if session.phase == .idle {
                        DiscoveryView()
                    } else {
                        SessionView()
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Micshare")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) { header }
            .safeAreaInset(edge: .bottom) { footer }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.06, green: 0.58, blue: 0.91))
                Image(systemName: "mic.fill").foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading) {
                Text("Micshare").font(.headline)
                Text("Cliente · microfone do PC").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            phasePill
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var phasePill: some View {
        let color: Color = switch session.phase {
        case .idle: .gray
        case .connecting: .yellow
        case .connected, .streaming: .green
        }
        return Text(session.phase.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.16))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(message).font(.subheadline)
            Spacer()
            Button { session.clearError() } label: {
                Image(systemName: "xmark").foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    private var footer: some View {
        HStack {
            Text("Micshare v0.5.1").font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text("Latência alvo: < 150ms").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }
}
