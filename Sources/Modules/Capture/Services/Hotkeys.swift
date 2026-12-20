import AppKit
import Carbon.HIToolbox
import XCastKit

enum HotkeyAction: String, CaseIterable, Identifiable, Sendable {
    case allInOne, captureArea, capturePrevious, captureFullscreen, captureWindow, selfTimer, scrolling, ocr
    case recordVideo, recordGIF, toggleDesktopIcons, history, annotateClipboard, pinClipboard
    var id: String { rawValue }
    var meta: (title: String, symbol: String) {
        switch self {
        case .allInOne: ("All-In-One", "square.grid.2x2")
        case .captureArea: ("Capture Area", "rectangle.dashed")
        case .capturePrevious: ("Capture Previous Area", "arrow.clockwise.square")
        case .captureFullscreen: ("Capture Fullscreen", "display")
        case .captureWindow: ("Capture Window", "macwindow")
        case .selfTimer: ("Self-Timer", "timer")
        case .scrolling: ("Scrolling Capture", "arrow.up.and.down.text.horizontal")
        case .ocr: ("Capture Text (OCR)", "text.viewfinder")
        case .recordVideo: ("Record Screen", "record.circle")
        case .recordGIF: ("Record GIF", "photo.stack")
        case .toggleDesktopIcons: ("Toggle Desktop Icons", "eye.slash")
        case .history: ("Open Capture History", "clock.arrow.circlepath")
        case .annotateClipboard: ("Annotate Clipboard Image", "doc.on.clipboard")
        case .pinClipboard: ("Pin Clipboard Image", "pin")
        }
    }
    var title: String { meta.title }
    var symbol: String { meta.symbol }
    func defaultHotkey(useSystemShortcuts: Bool) -> HotKeyCombo? {
        let co = UInt32(controlKey | optionKey), cs = UInt32(cmdKey | shiftKey)
        if useSystemShortcuts, let code: Int = switch self { case .captureFullscreen: kVK_ANSI_3; case .captureArea: kVK_ANSI_4; case .recordVideo: kVK_ANSI_5; default: nil } {
            return HotKeyCombo(keyCode: UInt32(code), carbonModifiers: cs)
        }
        let map: [HotkeyAction: (Int, UInt32)] = [
            .allInOne: (kVK_ANSI_1, co), .captureFullscreen: (kVK_ANSI_3, co), .captureArea: (kVK_ANSI_4, co), .recordVideo: (kVK_ANSI_5, co),
            .recordGIF: (kVK_ANSI_6, co), .captureWindow: (kVK_ANSI_W, co), .capturePrevious: (kVK_ANSI_P, co), .selfTimer: (kVK_ANSI_T, co | UInt32(shiftKey)),
            .scrolling: (kVK_ANSI_S, co), .ocr: (kVK_ANSI_O, co), .history: (kVK_ANSI_H, co), .toggleDesktopIcons: (kVK_ANSI_D, co | UInt32(shiftKey)),
        ]
        return map[self].map { HotKeyCombo(keyCode: UInt32($0.0), carbonModifiers: $0.1) }
    }
}

private struct LegacyHotkey: Codable { var keyCode: UInt32, modifiers: UInt32 }

@MainActor
final class HotkeyManager: ObservableObject {
    @Published private(set) var revision = 0
    private let preferences: PreferenceStore, useSystemShortcuts: () -> Bool
    var handler: ((HotkeyAction) -> Void)?, isActive = false
    private var registered: [HotKey] = []
    init(preferences: PreferenceStore, useSystemShortcuts: @escaping () -> Bool = { true }) { self.preferences = preferences; self.useSystemShortcuts = useSystemShortcuts }
    private func key(_ a: HotkeyAction) -> String { "capture.hotkey.\(a.rawValue)" }
    func hotkey(for a: HotkeyAction) -> HotKeyCombo? {
        if let data = preferences.data(forKey: key(a)) {
            if data.isEmpty { return nil }
            if let c = try? JSONDecoder().decode(HotKeyCombo.self, from: data) { return c }
            if let old = try? JSONDecoder().decode(LegacyHotkey.self, from: data) { return HotKeyCombo(keyCode: old.keyCode, carbonModifiers: old.modifiers) }
        }
        return a.defaultHotkey(useSystemShortcuts: useSystemShortcuts())
    }
    func set(_ hk: HotKeyCombo?, for a: HotkeyAction) { preferences.set(hk.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: key(a)); notifyDefaultsChanged() }
    func reset(_ a: HotkeyAction) { preferences.removeObject(forKey: key(a)); notifyDefaultsChanged() }
    func notifyDefaultsChanged() { reload(); revision &+= 1 }
    func unregisterAll() { registered.removeAll() }
    func reload() {
        unregisterAll(); guard isActive else { return }
        for a in HotkeyAction.allCases {
            guard let combo = hotkey(for: a) else { continue }
            if let hk = HotKey(combo: combo, handler: { [weak self] in self?.handler?(a) }) { registered.append(hk) }
            else { NSLog("XCast Capture: could not register \(combo.displayString) for \(a.title)") }
        }
    }
}

enum SystemShortcuts {
    static func apply(takeOver: Bool) {
        DispatchQueue.global(qos: .utility).async {
            let key = "AppleSymbolicHotKeys" as CFString, domain = "com.apple.symbolichotkeys" as CFString
            var dict = (CFPreferencesCopyAppValue(key, domain) as? [String: Any]) ?? [:], changed = false
            for (id, ascii, code) in [(28, 51, 20), (30, 52, 21), (184, 53, 23)] where ((dict["\(id)"] as? [String: Any])?["enabled"] as? Bool ?? true) == takeOver {
                dict["\(id)"] = ["enabled": !takeOver, "value": ["parameters": [ascii, code, 1_179_648], "type": "standard"]] as [String: Any]; changed = true
            }
            guard changed else { return }
            CFPreferencesSetAppValue(key, dict as CFDictionary, domain); CFPreferencesAppSynchronize(domain)
            _ = try? Subprocess.capture("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", arguments: ["-u"], timeout: 5)
        }
    }
}
