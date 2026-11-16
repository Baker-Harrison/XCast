import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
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
                    Text("No settings.").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "power").font(.system(size: 26)).foregroundStyle(.tertiary)
                    Text("\(info.1) is off").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    Text("Its commands, menu items and shortcuts are gone until you turn it back on.")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(info.1)
    }
}

struct AboutView: View {
    @ObservedObject var registry: ModuleRegistry

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "command")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(width: 96, height: 96)
            Text("XCast").font(.system(size: 26, weight: .bold))
            Text(version).foregroundStyle(.secondary)
            Text("A fast, keyboard-first launcher for macOS.")
            Text("\(registry.enabledIDs.count) of \(registry.modules.count) modules on")
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                shortcut("⌥Space", "Open XCast (configurable)")
                shortcut("↑ ↓", "Move selection")
                shortcut("↵ / ⌘↵", "Primary / secondary action")
                shortcut("⌘K", "Show all actions")
                shortcut("Esc", "Go back / close")
                shortcut("⌘,", "Settings")
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func shortcut(_ keys: String, _ description: String) -> some View {
        HStack {
            Text(keys).font(.system(size: 12, weight: .semibold, design: .monospaced)).frame(width: 90, alignment: .trailing)
            Text(description).foregroundStyle(.secondary)
        }
    }
}
