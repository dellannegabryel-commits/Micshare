import MicshareWire
import SwiftUI

/// Lista de PCs descobertos + botão de atualizar.
struct DiscoveryView: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("PC's na rede", systemImage: "radio")
                    .font(.headline)
                Spacer()
                if session.discovery.scanning {
                    ProgressView().controlSize(.small)
                }
                Button {
                    session.discovery.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }

            if session.discovery.servers.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "wifi").font(.title2).foregroundStyle(.secondary)
                    Text("Procurando o PC na rede local…").font(.subheadline).foregroundStyle(.secondary)
                    Text("Inicie o servidor no PC na mesma Wi-Fi.")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(28)
                .background(.background, in: RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(session.discovery.servers) { server in
                    Button {
                        session.connect(to: server)
                    } label: {
                        HStack {
                            Image(systemName: "desktopcomputer").foregroundStyle(.blue)
                            VStack(alignment: .leading) {
                                Text(server.name).font(.headline).foregroundStyle(.primary)
                                Text("\(server.host):\(server.ctrlPort)")
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(.background, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
