import Foundation

private func restoreSystemSwitchersAndReraise(_ signalNumber: Int32) {
    SymbolicHotKeys.enableAllSystemSwitchers()
    signal(signalNumber, SIG_DFL)
    raise(signalNumber)
}

@MainActor
enum SymbolicHotKeys {
    private static var disabled = Set<SymbolicHotKey>()
    private static var firstRun = true

    static func update(for shortcuts: [ShortcutConfig]) {
        if firstRun {
            firstRun = false
            enableAllSystemSwitchers()
            for sig in [SIGTERM, SIGINT, SIGHUP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
                signal(sig, restoreSystemSwitchersAndReraise)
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

    nonisolated static func enableAllSystemSwitchers() {
        for hk in SymbolicHotKey.allCases { CGSSetSymbolicHotKeyEnabled(hk.rawValue, true) }
    }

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
