import Foundation

enum Activity: String, Codable, CaseIterable {
    case tomato, shortBreak, longBreak

    var isBreak: Bool { self != .tomato }
    var title: String {
        switch self {
        case .tomato: "Focus"
        case .shortBreak: "Break"
        case .longBreak: "Long Break"
        }
    }
}

enum EndMode: String, Codable, CaseIterable, Identifiable {
    case ask, autostart, silent, syncHour

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: "Ask what to do"
        case .autostart: "Autostart next"
        case .silent: "Silently continue"
        case .syncHour: "Sync to hour"
        }
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum HotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case controlOptionT, commandShiftT, controlCommandT, optionShiftT, none

    var id: String { rawValue }
    var label: String {
        switch self {
        case .controlOptionT: "⌃⌥T"
        case .commandShiftT: "⌘⇧T"
        case .controlCommandT: "⌃⌘T"
        case .optionShiftT: "⌥⇧T"
        case .none: "None"
        }
    }
}
