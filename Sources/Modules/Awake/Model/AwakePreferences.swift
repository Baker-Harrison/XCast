import Foundation

enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case bolt, cup, eye, sun, pill, flame
    var id: String { rawValue }
    var label: String { meta.0 }
    var activeSymbol: String { meta.1 }
    var inactiveSymbol: String { meta.2 }

    private var meta: (String, String, String) {
        switch self {
        case .bolt: ("Bolt", "bolt.fill", "bolt")
        case .cup: ("Coffee", "cup.and.saucer.fill", "cup.and.saucer")
        case .eye: ("Eye", "eye.fill", "eye.slash")
        case .sun: ("Sun / Moon", "sun.max.fill", "moon.zzz")
        case .pill: ("Capsule", "capsule.fill", "capsule")
        case .flame: ("Flame", "flame.fill", "flame")
        }
    }
}

struct AwakeStats: Codable, Equatable {
    var sessions = 0
    var totalSeconds: Double = 0, longestSeconds: Double = 0
    var since = Date()
    var averageSeconds: Double? { sessions > 0 ? totalSeconds / Double(sessions) : nil }
    mutating func record(elapsed: TimeInterval) { totalSeconds += elapsed; longestSeconds = max(longestSeconds, elapsed) }
}

struct AwakePreferences: Codable, Equatable {
    var defaultDurationMinutes = 0
    var iconStyle = IconStyle.bolt
    var showRemainingTime = true, startSessionAtLaunch = false, endSessionOnSleep = false
    var notifyOnStart = false, notifyOnEnd = true, notifyBeforeEndMinutes = 0
    var hotkeyEnabled = true
    var defaultOptions = SessionOptions()
    var triggersEnabled = false
    var triggers: [Trigger] = []
    var driveAliveEnabled = false
    var driveAliveVolumes: [String] = []
    var driveAliveIntervalSeconds = 60
    var stats = AwakeStats()

    var defaultSessionKind: SessionKind { defaultDurationMinutes == 0 ? .indefinite : .duration(Double(defaultDurationMinutes) * 60) }
    var hasActiveTriggers: Bool { triggersEnabled && triggers.contains(where: \.isActive) }
    var driveAliveInterval: TimeInterval { Double(max(10, driveAliveIntervalSeconds)) }
    var keepsDrivesAlive: Bool { driveAliveEnabled && !driveAliveVolumes.isEmpty }
}
