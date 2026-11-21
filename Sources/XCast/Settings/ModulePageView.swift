import SwiftUI
import XCastKit

struct ModulePageView: View {
    let module: XCastModule
    @ObservedObject var registry: ModuleRegistry

    var body: some View {
        let info = (module.id, module.name, module.summary, module.symbol, module.color)
        let enabled = registry.enabledIDs.contains(info.0)
        VStack(spacing: 0) {
            ModulePageHeader(name: info.1, summary: info.2, symbol: info.3, color: info.4,
                             isEnabled: Binding(get: { enabled }, set: { registry.setEnabled(module, $0) }))
            Divider()
            if enabled {
                if let view = module.settingsView() {
                    view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    EmptyEditor(symbol: info.3, title: "No Additional Settings",
                                subtitle: "\(info.1) works out of the box with no extra configuration.")
                }
            } else {
                EmptyEditor(
                    symbol: "power",
                    title: "\(info.1) is Off",
                    subtitle: "Its commands, menu items and shortcuts stay hidden until you turn it back on.",
                    actionTitle: "Turn On \(info.1)",
                    action: { registry.setEnabled(module, true) }
                )
            }
        }
    }
}

struct AboutView: View {
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var settings: AppSettings

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "command")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 88, height: 88)
                Text("XCast").font(.system(size: 24, weight: .bold))
                Text(version).foregroundStyle(.secondary)
                Text("A fast, keyboard-first launcher for macOS.")
                Text("\(registry.enabledIDs.count) of \(registry.modules.count) modules on")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    shortcut(settings.launcherHotKey.displayString, "Open XCast (configurable)")
                    shortcut("↑ ↓", "Move selection")
                    shortcut("↵ / ⌘↵", "Primary / secondary action")
                    shortcut("⌘K", "Show all actions")
                    shortcut("Esc", "Go back / close")
                    shortcut("⌘,", "Settings")
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .padding(.horizontal, 24)
        }
    }

    private func shortcut(_ keys: String, _ description: String) -> some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(width: 100, alignment: .trailing)
            Text(description)
                .foregroundStyle(.secondary)
        }
    }
}
