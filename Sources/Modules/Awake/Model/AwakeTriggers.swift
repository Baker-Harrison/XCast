import Foundation

enum ConditionType: String, Codable, CaseIterable, Identifiable, Sendable {
    case appRunning, powerAdapter, batteryAbove, externalDisplay, schedule, wifi, audioPlaying, usbDevice
    var id: String { rawValue }
    var label: String { meta.0 }; var symbol: String { meta.1 }
    private var meta: (String, String) {
        switch self {
        case .appRunning: ("App is running", "app.badge"); case .powerAdapter: ("Power adapter is connected", "powerplug")
        case .batteryAbove: ("Battery level is above", "battery.75percent"); case .externalDisplay: ("External display is connected", "display.2")
        case .schedule: ("Time is within schedule", "calendar.badge.clock"); case .wifi: ("Connected to Wi-Fi network", "wifi")
        case .audioPlaying: ("Audio is playing", "speaker.wave.2"); case .usbDevice: ("USB device is connected", "cable.connector")
        }
    }
}

struct PowerReading: Equatable, Sendable { var onAC: Bool; var batteryPercent: Int? }

@MainActor
protocol TriggerReadings {
    var now: Date { get }; var power: PowerReading { get }; var runningBundleIDs: Set<String> { get }
    var externalDisplay: Bool { get }; var ssid: String? { get }; var audioPlaying: Bool { get }; var usbDevices: [String] { get }
}

struct TriggerCondition: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: ConditionType
    var negate = false, text = ""
    var number = 50, startMinutes = 9 * 60, endMinutes = 17 * 60, weekdays: Set<Int> = [2, 3, 4, 5, 6]

    @MainActor func isSatisfied(by r: TriggerReadings, calendar: Calendar = .current) -> Bool {
        let res: Bool = switch type {
        case .appRunning: !text.isEmpty && r.runningBundleIDs.contains(text)
        case .powerAdapter: r.power.onAC
        case .batteryAbove: (r.power.batteryPercent ?? 100) > number
        case .externalDisplay: r.externalDisplay
        case .wifi: !text.isEmpty && r.ssid == text
        case .audioPlaying: r.audioPlaying
        case .usbDevice: !text.isEmpty && r.usbDevices.contains { $0.localizedCaseInsensitiveContains(text) }
        case .schedule: isWithinSchedule(r.now, calendar: calendar)
        }
        return negate ? !res : res
    }

    func isWithinSchedule(_ date: Date, calendar: Calendar) -> Bool {
        let p = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let m = (p.hour ?? 0) * 60 + (p.minute ?? 0), wraps = startMinutes > endMinutes
        let inWindow = wraps ? (m >= startMinutes || m < endMinutes) : (m >= startMinutes && m < endMinutes)
        var day = p.weekday ?? 1
        if wraps && m < endMinutes { day = day == 1 ? 7 : day - 1 }
        return inWindow && weekdays.contains(day)
    }
}

struct Trigger: Codable, Identifiable, Equatable {
    var id = UUID(), name = "New Trigger", enabled = true
    var conditions: [TriggerCondition] = [TriggerCondition(type: .powerAdapter)], options = SessionOptions()
    var isActive: Bool { enabled && !conditions.isEmpty }
    @MainActor func matches(_ readings: TriggerReadings) -> Bool { isActive && conditions.allSatisfy { $0.isSatisfied(by: readings) } }
}
