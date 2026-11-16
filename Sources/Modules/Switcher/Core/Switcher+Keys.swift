import XCastKit
import AppKit

@MainActor
extension Switcher {
    static func normalize(_ flags: NSEvent.ModifierFlags, keyCode: UInt16) -> NSEvent.ModifierFlags {
        var f = flags.intersection(KeyCombo.relevantModifiers)
        if KeyCombo.specialKeys[Int(keyCode)] != nil && keyCode != KeyCode.tab && keyCode != KeyCode.space && keyCode != KeyCode.escape { f.remove(.function) }
        return f
    }

    func handleIdleKey(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        let f = Self.normalize(flags, keyCode: keyCode)
        for (i, sc) in prefs.shortcuts.enumerated() where sc.enabled && sc.nextKey.isSet && sc.nextKey.keyCode == keyCode {
            let base = sc.holdFlags.union(sc.nextKey.flags)
            let isNext = f == base
            let isPrev = !prefs.previousFlags.isEmpty && f == base.union(prefs.previousFlags) && !base.isSuperset(of: prefs.previousFlags)
            guard isNext || isPrev else { continue }
            if shouldIgnoreShortcutsForFrontmostApp() { return false }
            start(shortcutIndex: i, reverse: isPrev)
            return true
        }
        return false
    }

    func matches(_ combo: KeyCombo, keyCode: UInt16, extra: NSEvent.ModifierFlags) -> Bool {
        combo.isSet && combo.keyCode == keyCode && extra == combo.flags
    }

    func handleActiveKey(_ key: TapKey, flags: NSEvent.ModifierFlags) -> Bool {
        let keyCode = key.keyCode
        let f = Self.normalize(flags, keyCode: keyCode)
        let sc = shortcut
        let extra = holdReleased ? f : f.subtracting(sc.holdFlags)
        let prevFlags = prefs.previousFlags

        if keyCode == sc.nextKey.keyCode && sc.nextKey.isSet {
            let rest = extra.subtracting(sc.nextKey.flags)
            if !prevFlags.isEmpty && rest == prevFlags { cycle(-1) } else { cycle(1) }
            return true
        }
        for (i, other) in prefs.shortcuts.enumerated() where i != shortcutIndex && other.enabled && other.nextKey.keyCode == keyCode {
            if f == other.holdFlags.union(other.nextKey.flags) {
                start(shortcutIndex: i, reverse: false)
                return true
            }
        }

        if keyCode == KeyCode.returnKey || keyCode == KeyCode.enter { focusSelected(); return true }

        if search != nil {
            if matches(prefs.cancelKey, keyCode: keyCode, extra: extra) || keyCode == KeyCode.escape {
                if search?.isEmpty == false { search = ""; applySearch() } else { search = nil; applySearch() }
                return true
            }
            if keyCode == KeyCode.delete {
                if var s = search, !s.isEmpty { s.removeLast(); search = s; applySearch() }
                return true
            }
            if handleArrows(keyCode) { return true }
            if let chars = key.charactersIgnoringModifiers, !chars.isEmpty,
               chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                search = (search ?? "") + chars
                applySearch()
            }
            return true
        }

        if matches(prefs.cancelKey, keyCode: keyCode, extra: extra) { cancel(); return true }
        if matches(prefs.focusKey, keyCode: keyCode, extra: extra) { focusSelected(); return true }
        if handleArrows(keyCode) { return true }
        if prefs.vimKeysEnabled && extra.isEmpty {
            switch keyCode {
            case KeyCode.h: cycle(-1); return true
            case KeyCode.l: cycle(1); return true
            case KeyCode.k: moveVertical(.up); return true
            case KeyCode.j: moveVertical(.down); return true
            default: break
            }
        }
        if matches(prefs.searchKey, keyCode: keyCode, extra: extra) { search = ""; applySearch(); return true }
        if matches(prefs.closeKey, keyCode: keyCode, extra: extra) { act { $0.close() }; return true }
        if matches(prefs.minimizeKey, keyCode: keyCode, extra: extra) { act { $0.toggleMinimize() }; return true }
        if matches(prefs.fullscreenKey, keyCode: keyCode, extra: extra) { act { $0.toggleFullscreen() }; return true }
        if matches(prefs.hideKey, keyCode: keyCode, extra: extra) { act { $0.toggleHideApp() }; return true }
        if matches(prefs.quitKey, keyCode: keyCode, extra: extra) { act { $0.quitApp() }; return true }
        return true
    }

    func handleArrows(_ keyCode: UInt16) -> Bool {
        guard prefs.arrowKeysEnabled else { return false }
        switch keyCode {
        case KeyCode.left: cycle(-1)
        case KeyCode.right: cycle(1)
        case KeyCode.up: moveVertical(.up)
        case KeyCode.down: moveVertical(.down)
        default: return false
        }
        return true
    }

    func moveVertical(_ d: SwitcherPanel.Direction) {
        if !uiVisible || panel.isSingleColumn { cycle(d == .up ? -1 : 1); return }
        select(panel.index(from: selected, direction: d))
    }

    func shouldIgnoreShortcutsForFrontmostApp() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let focused = WindowManager.shared.frontmostWindow
        return prefs.exceptions.contains { rule in
            guard rule.matches(bundleId: front.bundleIdentifier, title: focused?.title) else { return false }
            switch rule.ignoreShortcuts {
            case .never: return false
            case .always: return true
            case .whenFullscreen: return focused?.isFullscreen ?? (front.processIdentifier == focused?.app.pid)
            }
        }
    }
}
