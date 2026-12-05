import AppKit
import SwiftUI
import XCastCore
import XCastKit

struct WindowsWorkspaceView: View {
    let module: WindowsModule
    @ObservedObject private var store: Store

    init(module: WindowsModule) { self.module = module; self.store = module.store }

    private static let sections: [(String, [String])] = [
        ("Halves & Full", ["left", "right", "up", "down", "maximize", "center"]),
        ("Quarters", ["topLeft", "topRight", "bottomLeft", "bottomRight"]),
        ("Thirds", ["leftThird", "centerThird", "rightThird", "leftTwoThirds", "rightTwoThirds"]),
        ("Displays & Actions", ["previousDisplay", "nextDisplay", "restore", "stayOnTop"]),
    ]

    var body: some View {
        let byKey = Dictionary(store.value.launcherCommands.compactMap { c in c.key.map { ($0, c) } }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 0) {
            topBar
            XCastHairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Self.sections, id: \.0) { title, keys in
                        let commands = keys.compactMap { byKey[$0] }
                        if !commands.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                XCastSectionHeader(title)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                                    ForEach(commands, id: \.stableID) { cmd in
                                        WindowLayoutTile(command: cmd) {
                                            if let message = module.run(cmd.stableID) {
                                                module.context.host.showHUD(message, symbol: WindowsModule.symbol(for: cmd))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }.padding(16)
            }
        }
    }

    private var topBar: some View {
        let targetApp = module.context.host.previousApp()
        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                if let icon = targetApp?.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                else { Image(systemName: "macwindow").font(.system(size: 13)).foregroundStyle(.secondary) }
                Text("Target:").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                Text(targetApp?.localizedName ?? "Frontmost Window").font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
            }
            Spacer()
            Toggle("Drag to Snap", isOn: $store.snapWindows).toggleStyle(.switch).controlSize(.mini).font(.system(size: 11.5))
            Toggle("Green Button", isOn: $store.showGreenButtonMenu).toggleStyle(.switch).controlSize(.mini).font(.system(size: 11.5))
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }
}

private struct WindowLayoutTile: View {
    let command: Command, action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: WindowsModule.symbol(for: command)).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(hovering ? XCastAccent.windows : Color.primary.opacity(0.75)).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(WindowsModule.launcherTitle(command)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                    if command.shortcutEnabled, let shortcut = command.shortcut {
                        Text(shortcut.displayString).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10).xcastCard(selected: hovering, tint: hovering ? XCastAccent.windows : nil, radius: 9)
        }.buttonStyle(.plain).onHover { hovering = $0 }.animation(.easeOut(duration: 0.1), value: hovering)
    }
}
