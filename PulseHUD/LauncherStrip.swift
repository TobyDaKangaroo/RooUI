#if os(macOS)
import SwiftUI

/// One-click AI apps.
struct LauncherStrip: View {
    let launcher: AILauncher
    let hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                card("Claude Code", symbol: "terminal") {
                    if launcher.openClaudeCode() { hide() }
                }
                ForEach(AIApp.all) { app in
                    card(app.title, symbol: app.symbol) {
                        launcher.open(app)
                        hide()
                    }
                }
            }

            if let message = launcher.message {
                Text(message).font(.callout).foregroundStyle(.orange)
            }
            if launcher.showsInstallCommand {
                HStack {
                    Text(ClaudeCode.installCommand)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                    Button("Copy") { launcher.copyInstallCommand() }
                }
            }
        }
    }

    private func card(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(.primary.opacity(0.08), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
#endif
