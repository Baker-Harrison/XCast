import AppKit
import Carbon.HIToolbox
import XCastKit

enum HotkeyAction: String, CaseIterable, Identifiable, Sendable {
    case allInOne, captureArea, capturePrevious, captureFullscreen, captureWindow, selfTimer, scrolling, ocr
    case recordVideo, recordGIF, toggleDesktopIcons, history, annotateClipboard, pinClipboard

    var id: String { rawValue }

    private var meta: (title: String, symbol: String) {
        switch self {
        case .allInOne: return ("All-In-One", "square.grid.2x2")
        case .captureArea: return ("Capture Area", "rectangle.dashed")
        case .capturePrevious: return ("Capture Previous Area", "arrow.clockwise.square")
        case .captureFullscreen: return ("Capture Fullscreen", "display")
        case .captureWindow: return ("Capture Window", "macwindow")
        case .selfTimer: return ("Self-Timer", "timer")
        case .scrolling: return ("Scrolling Capture", "arrow.up.and.down.text.horizontal")
        case .ocr: return ("Capture Text (OCR)", "text.viewfinder")
        case .recordVideo: return ("Record Screen", "record.circle")
        case .recordGIF: return ("Record GIF", "photo.stack")
        case .toggleDesktopIcons: return ("Toggle Desktop Icons", "eye.slash")
        case .history: return ("Open Capture History", "clock.arrow.circlepath")
        case .annotateClipboard: return ("Annotate Clipboard Image", "doc.on.clipboard")
        case .pinClipboard: return ("Pin Clipboard Image", "pin")
        }
    }

    var title: String { meta.title }
    var symbol: String { meta.symbol }

    func defaultHotkey(useSystemShortcuts: Bool) -> HotKeyCombo? {
        let co = UInt32(controlKey | optionKey), cs = UInt32(cmdKey | shiftKey)
        if useSystemShortcuts {
            switch self {
            case .captureFullscreen: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_3), carbonModifiers: cs)
            case .captureArea: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: cs)
            case .recordVideo: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_5), carbonModifiers: cs)
            default: break
            }
        }
        let map: [HotkeyAction: (Int, UInt32)] = [
            .allInOne: (kVK_ANSI_1, co), .captureFullscreen: (kVK_ANSI_3, co), .captureArea: (kVK_ANSI_4, co),
            .recordVideo: (kVK_ANSI_5, co), .recordGIF: (kVK_ANSI_6, co), .captureWindow: (kVK_ANSI_W, co),
            .capturePrevious: (kVK_ANSI_P, co), .selfTimer: (kVK_ANSI_T, co | UInt32(shiftKey)),
            .scrolling: (kVK_ANSI_S, co), .ocr: (kVK_ANSI_O, co), .history: (kVK_ANSI_H, co),
            .toggleDesktopIcons: (kVK_ANSI_D, co | UInt32(shiftKey)),
        ]
        return map[self].map { HotKeyCombo(keyCode: UInt32($0.0), carbonModifiers: $0.1) }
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
        preferences.set(hk.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: key(a))
        finishEdit()
    }

    func reset(_ a: HotkeyAction) {
        preferences.removeObject(forKey: key(a))
        finishEdit()
    }

    func notifyDefaultsChanged() { reload(); revision &+= 1 }

    private func finishEdit() { reload(); revision &+= 1; onChange?() }

    func reload() {
        unregisterAll()
        guard isActive else { return }
        for a in HotkeyAction.allCases {
            guard let combo = hotkey(for: a) else { continue }
            if let hk = HotKey(combo: combo, handler: { [weak self] in self?.handler?(a) }) {
                registered.append(hk)
            } else {
                NSLog("XCast Capture: could not register \(combo.display) for \(a.title)")
            }
        }
    }

    func unregisterAll() { registered.removeAll() }
}
