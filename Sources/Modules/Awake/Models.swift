import Foundation

/// Options that control how a session keeps the Mac awake.
struct SessionOptions: Codable, Equatable {
    var allowDisplaySleep = false
    var preventClosedDisplaySleep = false
    var endOnBatteryPower = false
    var batteryThresholdEnabled = false
    var batteryThreshold = 20
    var moveCursor = false
    var moveCursorMinutes = 5
}

enum SessionKind: Equatable {
    case indefinite
    case duration(TimeInterval)
    case untilDate(Date)
    case whileApp(bundleID: String, name: String)
    case whileDownloading(path: String)
    case trigger(id: UUID, name: String)

    var title: String {
        switch self {
        case .indefinite: return "Indefinitely"
        case .duration(let t): return "For \(Fmt.duration(t))"
        case .untilDate(let d): return "Until \(Fmt.dateTime(d))"
        case .whileApp(_, let name): return "While \(name) is running"
        case .whileDownloading(let path): return "While “\((path as NSString).lastPathComponent)” downloads"
        case .trigger(_, let name): return "Trigger: \(name)"
        }
    }
}

struct Session {
    var kind: SessionKind
    var options: SessionOptions
    let started: Date
    var endDate: Date?

    var remaining: TimeInterval? { endDate.map { max(0, $0.timeIntervalSinceNow) } }
    var isTrigger: Bool { if case .trigger = kind { return true }; return false }
}

// MARK: - Triggers

enum ConditionType: String, Codable, CaseIterable, Identifiable {
    case appRunning, powerAdapter, batteryAbove, externalDisplay, schedule, wifi, audioPlaying, usbDevice
    var id: String { rawValue }

    var label: String {
        switch self {
        case .appRunning: return "App is running"
        case .powerAdapter: return "Power adapter is connected"
        case .batteryAbove: return "Battery level is above"
        case .externalDisplay: return "External display is connected"
        case .schedule: return "Time is within schedule"
        case .wifi: return "Connected to Wi-Fi network"
        case .audioPlaying: return "Audio is playing"
        case .usbDevice: return "USB device is connected"
        }
    }

    var symbol: String {
        switch self {
        case .appRunning: return "app.badge"
        case .powerAdapter: return "powerplug"
        case .batteryAbove: return "battery.75percent"
        case .externalDisplay: return "display.2"
        case .schedule: return "calendar.badge.clock"
        case .wifi: return "wifi"
        case .audioPlaying: return "speaker.wave.2"
        case .usbDevice: return "cable.connector"
        }
    }
}

struct TriggerCondition: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: ConditionType
    var negate = false
    /// Bundle identifier, Wi-Fi SSID or USB product name, depending on type.
    var text = ""
    /// Battery percentage threshold.
    var number = 50
    /// Schedule window, as minutes after midnight.
    var startMinutes = 9 * 60
    var endMinutes = 17 * 60
    /// Calendar weekdays: 1 = Sunday … 7 = Saturday.
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]
}

struct Trigger: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "New Trigger"
    var enabled = true
    var conditions: [TriggerCondition] = [TriggerCondition(type: .powerAdapter)]
    var options = SessionOptions()
}

struct Stats: Codable, Equatable {
    var sessions = 0
    var totalSeconds: Double = 0
    var longestSeconds: Double = 0
    var since = Date()
}

// MARK: - Formatting

enum Fmt {
    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if m > 0 { return "\(m)m" }
        return "\(s)s"
    }

    /// Compact countdown for the menu bar, e.g. "1:04:09" or "12:30".
    static func countdown(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func dateTime(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? time(d) : d.formatted(date: .abbreviated, time: .shortened)
    }
}
