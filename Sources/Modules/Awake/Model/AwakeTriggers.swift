import Foundation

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

struct PowerReading: Equatable, Sendable {
    var onAC: Bool
    var batteryPercent: Int?
}

@MainActor
protocol TriggerReadings: AnyObject {
    var now: Date { get }
    var power: PowerReading { get }
    var runningBundleIDs: Set<String> { get }
    var externalDisplay: Bool { get }
    var ssid: String? { get }
    var audioPlaying: Bool { get }
    var usbDevices: [String] { get }
}

struct TriggerCondition: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: ConditionType
    var negate = false
    var text = ""
    var number = 50
    var startMinutes = 9 * 60
    var endMinutes = 17 * 60
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]

    @MainActor
    func isSatisfied(by readings: TriggerReadings, calendar: Calendar = .current) -> Bool {
        let result: Bool
        switch type {
        case .appRunning: result = !text.isEmpty && readings.runningBundleIDs.contains(text)
        case .powerAdapter: result = readings.power.onAC
        case .batteryAbove: result = (readings.power.batteryPercent ?? 100) > number
        case .externalDisplay: result = readings.externalDisplay
        case .wifi: result = !text.isEmpty && readings.ssid == text
        case .audioPlaying: result = readings.audioPlaying
        case .usbDevice:
            let needle = text.lowercased()
            result = !needle.isEmpty && readings.usbDevices.contains { $0.lowercased().contains(needle) }
        case .schedule: result = isWithinSchedule(readings.now, calendar: calendar)
        }
        return negate ? !result : result
    }

    func isWithinSchedule(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let wrapsMidnight = startMinutes > endMinutes
        let inWindow = wrapsMidnight
            ? (minute >= startMinutes || minute < endMinutes)
            : (minute >= startMinutes && minute < endMinutes)
        var day = parts.weekday ?? 1
        if wrapsMidnight && minute < endMinutes { day = day == 1 ? 7 : day - 1 }
        return inWindow && weekdays.contains(day)
    }
}

struct Trigger: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "New Trigger"
    var enabled = true
    var conditions: [TriggerCondition] = [TriggerCondition(type: .powerAdapter)]
    var options = SessionOptions()

    var isActive: Bool { enabled && !conditions.isEmpty }

    @MainActor
    func matches(_ readings: TriggerReadings) -> Bool {
        isActive && conditions.allSatisfy { $0.isSatisfied(by: readings) }
    }
}
