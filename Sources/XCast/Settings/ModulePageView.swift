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
                    EmptyEditor(symbol: info.3, title: "No Settings")
                }
            } else {
                EmptyEditor(symbol: "power", title: "\(info.1) is Off", actionTitle: "Turn On \(info.1)") {
                    registry.setEnabled(module, true)
                }
            }
        }
    }
}

struct AboutView: View {
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var settings: AppSettings

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "Version \(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "0"))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                XCastIconBadge(symbol: "command", color: .accentColor, size: 64)
                VStack(spacing: 3) {
                    Text("XCast").font(.system(size: 22, weight: .bold))
                    Text("\(version) · \(registry.enabledIDs.count)/\(registry.modules.count) modules active")
                        .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
                VStack(spacing: 6) {
                    ForEach([
                        (settings.launcherHotKey.displayString, "Open XCast"),
                        ("⌘1 – ⌘7", "Open workspace"), ("↑ ↓", "Navigate"),
                        ("↵ / ⌘↵", "Primary / secondary action"), ("⌘K", "Actions"),
                        ("Esc", "Back / close"), ("⌘,", "Settings")
                    ], id: \.1) { keys, description in
                        HStack {
                            Text(description).font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer()
                            XCastKeyCap(keys)
                        }
                    }
                }
                .padding(14).frame(maxWidth: 320).xcastCard(radius: 10).padding(.top, 8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 44).padding(.horizontal, 24)
        }
    }
}
