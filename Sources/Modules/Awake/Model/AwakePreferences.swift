import Foundation

enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case bolt, cup, eye, sun, pill, flame
    var id: String { rawValue }

    var label: String {
        switch self {
        case .bolt: return "Bolt"
        case .cup: return "Coffee"
        case .eye: return "Eye"
        case .sun: return "Sun / Moon"
        case .pill: return "Capsule"
        case .flame: return "Flame"
        }
    }

    var activeSymbol: String {
        switch self {
        case .bolt: return "bolt.fill"
        case .cup: return "cup.and.saucer.fill"
        case .eye: return "eye.fill"
        case .sun: return "sun.max.fill"
        case .pill: return "capsule.fill"
        case .flame: return "flame.fill"
        }
    }

    var inactiveSymbol: String {
        switch self {
        case .bolt: return "bolt"
        case .cup: return "cup.and.saucer"
        case .eye: return "eye.slash"
        case .sun: return "moon.zzz"
        case .pill: return "capsule"
        case .flame: return "flame"
        }
    }
}

enum MenuBarIconMode: String, Codable, CaseIterable, Identifiable {
    case always, whileActive, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .always: return "Always"
        case .whileActive: return "Only during a session"
        case .never: return "Never (use XCast’s menu)"
        }
    }
}

struct AwakeStats: Codable, Equatable {
    var sessions = 0
    var totalSeconds: Double = 0
    var longestSeconds: Double = 0
    var since = Date()

    var averageSeconds: Double? { sessions > 0 ? totalSeconds / Double(sessions) : nil }

    mutating func record(elapsed: TimeInterval) {
        totalSeconds += elapsed
        longestSeconds = max(longestSeconds, elapsed)
    }
}

struct AwakePreferences: Codable, Equatable {
    var menuBarIcon = MenuBarIconMode.whileActive
    var defaultDurationMinutes = 0
    var iconStyle = IconStyle.bolt
    var showRemainingTime = true
    var startSessionAtLaunch = false
    var endSessionOnSleep = false
    var notifyOnStart = false
    var notifyOnEnd = true
    var notifyBeforeEndMinutes = 0
    var hotkeyEnabled = true
    var defaultOptions = SessionOptions()
    var triggersEnabled = false
    var triggers: [Trigger] = []
    var driveAliveEnabled = false
    var driveAliveVolumes: [String] = []
    var driveAliveIntervalSeconds = 60
    var stats = AwakeStats()

    var defaultSessionKind: SessionKind {
        defaultDurationMinutes == 0 ? .indefinite : .duration(Double(defaultDurationMinutes) * 60)
    }

    var hasActiveTriggers: Bool { triggersEnabled && triggers.contains(where: \.isActive) }

    var driveAliveInterval: TimeInterval { Double(max(10, driveAliveIntervalSeconds)) }

    var keepsDrivesAlive: Bool { driveAliveEnabled && !driveAliveVolumes.isEmpty }
}
