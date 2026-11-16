import AppKit
import XCastKit
import Combine
import Foundation

enum Activity: String, Codable, CaseIterable {
    case tomato
    case shortBreak
    case longBreak

    var isBreak: Bool { self != .tomato }

    var title: String {
        switch self {
        case .tomato: return "Focus"
        case .shortBreak: return "Break"
        case .longBreak: return "Long Break"
        }
    }
}

enum EndMode: String, Codable, CaseIterable, Identifiable {
    case ask
    case autostart
    case silent
    case syncHour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return "Ask what to do"
        case .autostart: return "Autostart next"
        case .silent: return "Silently continue"
        case .syncHour: return "Sync to hour"
        }
    }

    var detail: String {
        switch self {
        case .ask:
            return "When a session is over, an alert asks what to do next. You can extend the current session, or start a break."
        case .autostart:
            return "When a session is over, the next one starts automatically."
        case .silent:
            return "When a session ends there is no alert. Only the menu bar icon shows that the session is over and it's time for a break."
        case .syncHour:
            return "A new session starts at 0 minutes past each hour. Extending sessions, pausing and long breaks are turned off."
        }
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum HotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case controlOptionT
    case commandShiftT
    case controlCommandT
    case optionShiftT
    case none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .controlOptionT: return "⌃⌥T"
        case .commandShiftT: return "⌘⇧T"
        case .controlCommandT: return "⌃⌘T"
        case .optionShiftT: return "⌥⇧T"
        case .none: return "None"
        }
    }
}
