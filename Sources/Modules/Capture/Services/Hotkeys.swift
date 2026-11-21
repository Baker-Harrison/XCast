import AppKit
import Carbon.HIToolbox
import XCastKit

enum HotkeyAction: String, CaseIterable, Identifiable, Sendable {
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

    func defaultHotkey(useSystemShortcuts: Bool) -> HotKeyCombo? {
        let co = UInt32(controlKey | optionKey)
        let cs = UInt32(cmdKey | shiftKey)
        if useSystemShortcuts {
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
        case .selfTimer: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: co | UInt32(shiftKey))
        case .scrolling: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: co)
        case .ocr: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: co)
        case .history: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_H), carbonModifiers: co)
        case .toggleDesktopIcons: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: co | UInt32(shiftKey))
        case .annotateClipboard, .pinClipboard: return nil
        }
    }
}

extension HotKeyCombo {
    var display: String { displayString }
}

private struct LegacyHotkey: Codable {
    var keyCode: UInt32
    var modifiers: UInt32
}

@MainActor
final class HotkeyManager: ObservableObject {
    @Published private(set) var revision = 0
    private let preferences: PreferenceStore
    private let useSystemShortcuts: () -> Bool
    var handler: ((HotkeyAction) -> Void)?
    var onChange: (() -> Void)?
    var isActive = false

    private var registered: [HotKey] = []

    init(preferences: PreferenceStore, useSystemShortcuts: @escaping () -> Bool = { true }) {
        self.preferences = preferences
        self.useSystemShortcuts = useSystemShortcuts
    }

    private func key(_ a: HotkeyAction) -> String { "capture.hotkey.\(a.rawValue)" }

    func hotkey(for a: HotkeyAction) -> HotKeyCombo? {
        if let data = preferences.data(forKey: key(a)) {
            if data.isEmpty { return nil }
            if let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) { return combo }
            if let old = try? JSONDecoder().decode(LegacyHotkey.self, from: data) {
                return HotKeyCombo(keyCode: old.keyCode, carbonModifiers: old.modifiers)
            }
        }
        return a.defaultHotkey(useSystemShortcuts: useSystemShortcuts())
    }

    func set(_ hk: HotKeyCombo?, for a: HotkeyAction) {
        if let hk, let data = try? JSONEncoder().encode(hk) {
            preferences.set(data, forKey: key(a))
        } else {
            preferences.set(Data(), forKey: key(a))
        }
        reload()
        revision &+= 1
        onChange?()
    }

    func reset(_ a: HotkeyAction) {
        preferences.removeObject(forKey: key(a))
        reload()
        revision &+= 1
        onChange?()
    }

    func notifyDefaultsChanged() {
        reload()
        revision &+= 1
    }

    func reload() {
        unregisterAll()
        guard isActive else { return }
        for a in HotkeyAction.allCases {
            guard let combo = hotkey(for: a) else { continue }
            if let hk = HotKey(combo: combo, handler: { [weak self] in
                self?.handler?(a)
            }) {
                registered.append(hk)
            } else {
                NSLog("XCast Capture: could not register \(combo.display) for \(a.title)")
            }
        }
    }

    func unregisterAll() {
        registered.removeAll()
    }
}
