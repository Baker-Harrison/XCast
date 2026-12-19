import AppKit
import SwiftUI
import XCastCore
import XCastKit

struct WindowsWorkspaceView: View {
    let module: WindowsModule
    @ObservedObject private var store: Store

    @State private var preview: OverlayController?
    @State private var targetScreen: NSScreen?

    init(module: WindowsModule) { self.module = module; self.store = module.store }

    private func updatePreview(_ command: Command, hovering: Bool) {
        guard hovering, let screen = targetScreen,
              let target = store.command(command.stableID, axis: WindowEngine.axis(of: screen)),
              target.kind == .custom, !target.target.isEmpty else {
            preview?.hide()
            return
        }
        let rect = module.engine.rect(for: target.target, on: screen)
        preview?.show(activation: [:], target: (screen, rect))
    }

    private static let sections: [(String, [String])] = [
        ("Standard", ["left", "maximize", "right", "up", "center", "down"]),
        ("Quarters", ["topLeft", "topRight", "bottomLeft", "bottomRight"]),
        ("Thirds", ["leftThird", "centerThird", "rightThird", "leftTwoThirds", "rightTwoThirds"]),
        ("More", ["previousDisplay", "nextDisplay", "restore", "stayOnTop"]),
    ]

    @State private var group = 0
    @Environment(\.finishWorkspace) private var finish

    var body: some View {
        let byKey = Dictionary(store.value.launcherCommands.compactMap { c in c.key.map { ($0, c) } }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 12) {
            topBar
            Picker("Layouts", selection: $group) {
                ForEach(Self.sections.indices, id: \.self) { i in Text(Self.sections[i].0).tag(i) }
            }.pickerStyle(.segmented).labelsHidden()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(Self.sections[group].1.compactMap { byKey[$0] }, id: \.stableID) { cmd in
                    WindowLayoutTile(command: cmd) {
                        preview?.hide()
                        if let message = module.run(cmd.stableID) {
                            module.context.host.showHUD(message, symbol: WindowsModule.symbol(for: cmd))
                        } else { finish() }
                    }
                    .onHover { updatePreview(cmd, hovering: $0) }
                }
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 18)
        .onAppear {
            preview = OverlayController(store: store, level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1))
            if let app = module.context.host.previousApp(), let frame = module.engine.focusedWindow(of: app)?.frame {
                targetScreen = module.engine.screen(containing: frame)
            }
        }
        .onChange(of: group) { preview?.hide() }
        .onDisappear { preview?.hide() }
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
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }
}

private struct WindowLayoutTile: View {
    let command: Command, action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                if command.kind == .special {
                    Image(systemName: WindowsModule.symbol(for: command)).font(.system(size: 25)).frame(height: 42)
                } else {
                    Image(nsImage: CommandIcon.image(for: command, size: NSSize(width: 72, height: 42)))
                }
                Text(WindowsModule.launcherTitle(command)).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .xcastCard(selected: hovering, radius: 12)
        }.buttonStyle(.plain).onHover { hovering = $0 }.animation(.easeOut(duration: 0.1), value: hovering)
    }
}
