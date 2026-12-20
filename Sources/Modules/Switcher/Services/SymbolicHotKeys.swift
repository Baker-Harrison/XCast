import Carbon.HIToolbox
import Foundation

@MainActor
final class SystemSwitcherKeys {
    private(set) var disabled = Set<SymbolicHotKey>()
    private let isEnabled: (SymbolicHotKey) -> Bool
    private let setEnabled: (SymbolicHotKey, Bool) -> Void

    init(isEnabled: @escaping (SymbolicHotKey) -> Bool = { CGSIsSymbolicHotKeyEnabled($0.rawValue) }, setEnabled: @escaping (SymbolicHotKey, Bool) -> Void = { CGSSetSymbolicHotKeyEnabled($0.rawValue, $1) }) {
        self.isEnabled = isEnabled
        self.setEnabled = setEnabled
    }

    func update(for shortcuts: [ShortcutConfig]) {
        let wanted = Self.wantedKeys(for: shortcuts)
        for hk in SymbolicHotKey.allCases {
            if wanted.contains(hk) && !disabled.contains(hk) && isEnabled(hk) && disabled.insert(hk).inserted {
                setEnabled(hk, false)
            } else if !wanted.contains(hk) && disabled.remove(hk) != nil {
                setEnabled(hk, true)
            }
        }
    }

    nonisolated static func wantedKeys(for shortcuts: [ShortcutConfig]) -> Set<SymbolicHotKey> {
        var wanted = Set<SymbolicHotKey>()
        for s in shortcuts where s.enabled && s.holdFlags == .command {
            if s.nextKey.keyCode == UInt16(kVK_Tab) { wanted.formUnion([.commandTab, .commandShiftTab]) }
            if s.nextKey.keyCode == UInt16(kVK_ANSI_Grave) { wanted.insert(.commandKeyAboveTab) }
        }
        return wanted
    }

    func restoreAll() {
        for hk in disabled { setEnabled(hk, true) }
        disabled = []
    }
}
