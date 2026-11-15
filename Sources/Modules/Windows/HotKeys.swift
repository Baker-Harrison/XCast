import AppKit
import XCastKit

/// Registers a global shortcut for every enabled command, through XCast's single Carbon hotkey handler.
@MainActor
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()
    private var keys: [HotKey] = []
    /// Shortcuts that couldn't be registered, usually because another app already uses them.
    @Published private(set) var unavailable: [Shortcut] = []

    func reload() {
        keys.removeAll()
        let st = Store.shared
        var failed: [Shortcut] = []
        defer { if failed != unavailable { unavailable = failed } }
        // While a shortcut is being recorded, its keys must reach the recorder instead of moving windows.
        guard !st.recordingShortcut else { return }
        // Shortcuts act on the focused window's display orientation, so the matching set is resolved at fire time.
        var seen: [Shortcut] = []
        for cmd in st.horizontalCommands + st.verticalCommands {
            guard cmd.kind != .divider, !cmd.isHiddenFeature, cmd.shortcutEnabled, let sc = cmd.shortcut, !seen.contains(sc) else { continue }
            seen.append(sc)
            if let key = HotKey(combo: sc, handler: { MainActor.assumeIsolated { HotKeyCenter.fire(shortcut: sc) } }) {
                keys.append(key)
            } else {
                failed.append(sc)
                NSLog("XCast Window Snapping: could not register \(sc.displayString)")
            }
        }
    }

    func stop() {
        keys.removeAll()
        unavailable = []
    }

    private static func fire(shortcut sc: Shortcut) {
        guard Accessibility.trusted else {
            XCastHost.showHUD(SnapFailure.noPermission.message, "exclamationmark.triangle.fill")
            return
        }
        let engine = WindowEngine.shared
        guard let w = engine.focusedWindow(), let f = w.frame else { NSSound.beep(); return }
        let axis = WindowEngine.axis(of: engine.screen(containing: f))
        if let cmd = Store.shared.commands(axis).first(where: { $0.shortcutEnabled && $0.shortcut == sc }),
           let failure = engine.perform(cmd, on: w), failure != .ignored {
            NSSound.beep()
        }
    }
}
