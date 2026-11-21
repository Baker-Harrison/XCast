import AppKit
import XCastKit

@MainActor
final class HotKeyCenter: ObservableObject {
    private let store: Store
    private let engine: WindowEngine
    private let context: ModuleContext
    private var keys: [HotKey] = []
    @Published private(set) var unavailable: [Shortcut] = []

    init(store: Store, engine: WindowEngine, context: ModuleContext) {
        self.store = store
        self.engine = engine
        self.context = context
    }

    func reload() {
        keys.removeAll()
        var failed: [Shortcut] = []
        defer { if failed != unavailable { unavailable = failed } }
        guard !store.recordingShortcut else { return }
        for shortcut in store.value.hotKeyShortcuts {
            if let key = HotKey(combo: shortcut, handler: { [weak self] in self?.fire(shortcut) }) {
                keys.append(key)
            } else {
                failed.append(shortcut)
                NSLog("XCast Window Snapping: could not register \(shortcut.displayString)")
            }
        }
    }

    var registeredCount: Int { keys.count }

    func stop() {
        keys.removeAll()
        unavailable = []
    }

    private func fire(_ shortcut: Shortcut) {
        guard context.isGranted(.accessibility) else {
            context.host.showHUD(SnapFailure.noPermission.message, symbol: "exclamationmark.triangle.fill")
            return
        }
        guard let window = engine.focusedWindow(), let frame = window.frame else { NSSound.beep(); return }
        let axis = WindowEngine.axis(of: engine.screen(containing: frame))
        if let command = store.value.command(for: shortcut, axis: axis),
           let failure = engine.perform(command, on: window), failure != .ignored {
            NSSound.beep()
        }
    }
}
