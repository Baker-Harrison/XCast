import AppKit
import Carbon.HIToolbox
import XCastKit

enum HotkeyAction: String, CaseIterable, Identifiable {
    case allInOne, captureArea, capturePrevious, captureFullscreen, captureWindow, selfTimer, scrolling, ocr
    case recordVideo, recordGIF, toggleDesktopIcons, history, annotateClipboard, pinClipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allInOne: return "All-In-One"
        case .captureArea: return "Capture Area"
        case .capturePrevious: return "Capture Previous Area"
        case .captureFullscreen: return "Capture Fullscreen"
        case .captureWindow: return "Capture Window"
        case .selfTimer: return "Self-Timer"
        case .scrolling: return "Scrolling Capture"
        case .ocr: return "Capture Text (OCR)"
        case .recordVideo: return "Record Screen"
        case .recordGIF: return "Record GIF"
        case .toggleDesktopIcons: return "Toggle Desktop Icons"
        case .history: return "Open Capture History"
        case .annotateClipboard: return "Annotate Clipboard Image"
        case .pinClipboard: return "Pin Clipboard Image"
        }
    }

    var defaultHotkey: HotKeyCombo? {
        let co = UInt32(controlKey | optionKey)
        let cs = UInt32(cmdKey | shiftKey)
        if Prefs.useSystemShortcuts {
            switch self {
            case .captureFullscreen: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_3), carbonModifiers: cs)
            case .captureArea: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: cs)
            case .recordVideo: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_5), carbonModifiers: cs)
            default: break
            }
        }
        switch self {
        case .allInOne: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_1), carbonModifiers: co)
        case .captureFullscreen: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_3), carbonModifiers: co)
        case .captureArea: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: co)
        case .recordVideo: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_5), carbonModifiers: co)
        case .recordGIF: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_6), carbonModifiers: co)
        case .captureWindow: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_W), carbonModifiers: co)
        case .capturePrevious: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: co)
        // ⌃⌥T and ⌃⌥D belong to Window Snapping, so these two add ⇧.
        case .selfTimer: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: co | UInt32(shiftKey))
        case .scrolling: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: co)
        case .ocr: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: co)
        case .history: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_H), carbonModifiers: co)
        case .toggleDesktopIcons: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: co | UInt32(shiftKey))
        case .annotateClipboard, .pinClipboard: return nil
        }
    }
}

/// Key names that follow the current keyboard layout (the shortcut list and keystroke overlay use them).
enum Hotkey {
    static func keyName(_ code: UInt32) -> String {
        let special: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        ]
        if let s = special[Int(code)] { return s }
        return character(code)?.uppercased() ?? "?"
    }

    static func character(_ code: UInt32) -> String? {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var len = 0
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        guard status == noErr, len > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: len)
    }

}

extension HotKeyCombo {
    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if carbonModifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        return f
    }

    var modifierString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    var display: String { modifierString + Hotkey.keyName(keyCode) }
}

/// How the standalone app stored a shortcut ({keyCode, modifiers}); read once when migrating.
private struct LegacyHotkey: Codable {
    var keyCode: UInt32
    var modifiers: UInt32
}

/// Capture's global shortcuts, registered through XCast's shared `HotKey` handler.
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    var handler: ((HotkeyAction) -> Void)?
    var onChange: (() -> Void)?
    /// False while the module is stopped: nothing gets registered.
    var isActive = false

    private var registered: [HotKey] = []

    private func key(_ a: HotkeyAction) -> String { "capture.hotkey.\(a.rawValue)" }

    func hotkey(for a: HotkeyAction) -> HotKeyCombo? {
        if let data = UserDefaults.standard.data(forKey: key(a)) {
            if data.isEmpty { return nil }
            if let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) { return combo }
            if let old = try? JSONDecoder().decode(LegacyHotkey.self, from: data) {
                return HotKeyCombo(keyCode: old.keyCode, carbonModifiers: old.modifiers)
            }
        }
        return a.defaultHotkey
    }

    func set(_ hk: HotKeyCombo?, for a: HotkeyAction) {
        if let hk, let data = try? JSONEncoder().encode(hk) {
            UserDefaults.standard.set(data, forKey: key(a))
        } else {
            UserDefaults.standard.set(Data(), forKey: key(a))
        }
        reload()
        onChange?()
    }

    func reset(_ a: HotkeyAction) {
        UserDefaults.standard.removeObject(forKey: key(a))
        reload()
        onChange?()
    }

    func reload() {
        unregisterAll()
        guard isActive else { return }
        for a in HotkeyAction.allCases {
            guard let combo = hotkey(for: a) else { continue }
            if let hk = HotKey(combo: combo, handler: { [weak self] in
                MainActor.assumeIsolated { self?.handler?(a) }
            }) {
                registered.append(hk)
            } else {
                NSLog("XCast Capture: could not register \(combo.display) for \(a.title)")
            }
        }
    }

    /// Dropping a `HotKey` unregisters it.
    func unregisterAll() {
        registered.removeAll()
    }
}
