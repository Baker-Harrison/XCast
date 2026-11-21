import Foundation

private func restoreSystemSwitchersAndReraise(_ signalNumber: Int32) {
    SystemSwitcherKeys.enableAllSystemSwitchers()
    signal(signalNumber, SIG_DFL)
    raise(signalNumber)
}

@MainActor
final class SystemSwitcherKeys {
    private(set) var disabled = Set<SymbolicHotKey>()
    private var firstRun = true
    private let setEnabled: (SymbolicHotKey, Bool) -> Void

    init(setEnabled: @escaping (SymbolicHotKey, Bool) -> Void = { CGSSetSymbolicHotKeyEnabled($0.rawValue, $1) }) {
        self.setEnabled = setEnabled
    }

    func update(for shortcuts: [ShortcutConfig]) {
        if firstRun {
            firstRun = false
            Self.enableAllSystemSwitchers()
            for sig in [SIGTERM, SIGINT, SIGHUP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
                signal(sig, restoreSystemSwitchersAndReraise)
            }
        }
        let wanted = Self.wantedKeys(for: shortcuts)
        for hk in SymbolicHotKey.allCases {
            if wanted.contains(hk) && !disabled.contains(hk) {
                setEnabled(hk, false)
                disabled.insert(hk)
            } else if !wanted.contains(hk) && disabled.contains(hk) {
                setEnabled(hk, true)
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

    func restoreAll() {
        for hk in disabled { setEnabled(hk, true) }
        disabled = []
    }
}
