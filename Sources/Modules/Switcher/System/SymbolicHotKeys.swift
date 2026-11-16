import Foundation

/// Disables the macOS ⌘⇥ / ⌘` switchers while one of Window Switcher's shortcuts uses them,
/// and turns them back on when the module stops, XCast quits, or XCast crashes.
@MainActor
enum SymbolicHotKeys {
    private static var disabled = Set<SymbolicHotKey>()
    private static var firstRun = true

    static func update(for shortcuts: [ShortcutConfig]) {
        if firstRun {
            firstRun = false
            // Recover from a previous crash that may have left the system switcher disabled.
            for hk in SymbolicHotKey.allCases { CGSSetSymbolicHotKeyEnabled(hk.rawValue, true) }
            for sig in [SIGTERM, SIGINT, SIGHUP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
                signal(sig) { s in
                    for hk in SymbolicHotKey.allCases { CGSSetSymbolicHotKeyEnabled(hk.rawValue, true) }
                    signal(s, SIG_DFL)
                    raise(s)
                }
            }
        }
        let wanted = wantedKeys(for: shortcuts)
        for hk in SymbolicHotKey.allCases {
            if wanted.contains(hk) && !disabled.contains(hk) {
                CGSSetSymbolicHotKeyEnabled(hk.rawValue, false)
                disabled.insert(hk)
            } else if !wanted.contains(hk) && disabled.contains(hk) {
                CGSSetSymbolicHotKeyEnabled(hk.rawValue, true)
                disabled.remove(hk)
            }
        }
    }

    /// The system shortcuts that must be off for these shortcuts to reach the switcher.
    nonisolated static func wantedKeys(for shortcuts: [ShortcutConfig]) -> Set<SymbolicHotKey> {
        var wanted = Set<SymbolicHotKey>()
        for s in shortcuts where s.enabled && s.holdFlags == .command {
            if s.nextKey.keyCode == KeyCode.tab { wanted.formUnion([.commandTab, .commandShiftTab]) }
            if s.nextKey.keyCode == KeyCode.grave { wanted.insert(.commandKeyAboveTab) }
        }
        return wanted
    }

    static func restoreAll() {
        for hk in disabled { CGSSetSymbolicHotKeyEnabled(hk.rawValue, true) }
        disabled = []
    }
}
