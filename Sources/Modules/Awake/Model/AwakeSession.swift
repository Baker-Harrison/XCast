import Foundation
import XCastKit

enum AwakeFormat {
    static let durationPresets = [15, 30, 45, 60, 120, 180, 240, 480, 720], extensionPresets = [15, 30, 60, 120]
    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded()), d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return m > 0 ? "\(m)m" : "\(s)s"
    }
    static func countdown(_ t: TimeInterval) -> String { XCastFormat.clock(t.rounded(.up)) }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func dateTime(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? time(d) : d.formatted(date: .abbreviated, time: .shortened) }
    static func minutesOrHours(_ m: Int) -> String { m < 60 ? "\(m) Minute\(m == 1 ? "" : "s")" : "\(m / 60) Hour\(m == 60 ? "" : "s")" }
}

enum AwakeDurationQuery {
    static let longest: TimeInterval = 7 * 86400
    private static let regex = try? NSRegularExpression(pattern: #"^(?:keep\s+)?(?:awake|caffeinate|amphetamine|coffee)\s+(?:for\s+)?(\d+(?:\.\d+)?)\s*(s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?)?$"#)
    static func seconds(in query: String) -> TimeInterval? {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex, let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nr = Range(m.range(at: 1), in: text), let n = Double(text[nr]), n > 0 else { return nil }
        let u = Range(m.range(at: 2), in: text).map { String(text[$0]) } ?? "m"
        let s = n * (u.hasPrefix("h") ? 3600 : u.hasPrefix("s") ? 1 : 60)
        return s <= longest ? s : nil
    }
}

enum IconStyle: String, Codable, CaseIterable, Identifiable {
    case bolt, cup, eye, sun, pill, flame
    var id: String { rawValue }
    var label: String { meta.0 }; var activeSymbol: String { meta.1 }; var inactiveSymbol: String { meta.2 }
    private var meta: (String, String, String) {
        switch self {
        case .bolt: ("Bolt", "bolt.fill", "bolt"); case .cup: ("Coffee", "cup.and.saucer.fill", "cup.and.saucer")
        case .eye: ("Eye", "eye.fill", "eye.slash"); case .sun: ("Sun / Moon", "sun.max.fill", "moon.zzz")
        case .pill: ("Capsule", "capsule.fill", "capsule"); case .flame: ("Flame", "flame.fill", "flame")
        }
    }
}

struct AwakeStats: Codable, Equatable {
    var sessions = 0, totalSeconds: Double = 0, longestSeconds: Double = 0, since = Date()
    var averageSeconds: Double? { sessions > 0 ? totalSeconds / Double(sessions) : nil }
    mutating func record(elapsed: TimeInterval) { totalSeconds += elapsed; longestSeconds = max(longestSeconds, elapsed) }
}

struct AwakePreferences: Codable, Equatable {
    var defaultDurationMinutes = 0, iconStyle = IconStyle.bolt
    var showRemainingTime = true, startSessionAtLaunch = false, endSessionOnSleep = false
    var notifyOnStart = false, notifyOnEnd = true, notifyBeforeEndMinutes = 0, hotkeyEnabled = true
    var defaultOptions = SessionOptions()
    var triggersEnabled = false, triggers: [Trigger] = []
    var driveAliveEnabled = false, driveAliveVolumes: [String] = [], driveAliveIntervalSeconds = 60
    var stats = AwakeStats()
    var defaultSessionKind: SessionKind { defaultDurationMinutes == 0 ? .indefinite : .duration(Double(defaultDurationMinutes) * 60) }
    var hasActiveTriggers: Bool { triggersEnabled && triggers.contains(where: \.isActive) }
    var driveAliveInterval: TimeInterval { Double(max(10, driveAliveIntervalSeconds)) }
    var keepsDrivesAlive: Bool { driveAliveEnabled && !driveAliveVolumes.isEmpty }
}

struct SessionOptions: Codable, Equatable {
    var allowDisplaySleep = false, preventClosedDisplaySleep = false, endOnBatteryPower = false
    var batteryThresholdEnabled = false, batteryThreshold = 20, moveCursor = false, moveCursorMinutes = 5
}

enum SessionKind: Equatable {
    case indefinite, duration(TimeInterval), untilDate(Date)
    case whileApp(bundleID: String, name: String), whileDownloading(path: String), trigger(id: UUID, name: String)
    var title: String {
        switch self {
        case .indefinite: "Indefinitely"; case .duration(let t): "For \(AwakeFormat.duration(t))"
        case .untilDate(let d): "Until \(AwakeFormat.dateTime(d))"; case .whileApp(_, let n): "While \(n) is running"
        case .whileDownloading(let p): "While “\((p as NSString).lastPathComponent)” downloads"; case .trigger(_, let n): "Trigger: \(n)"
        }
    }
    var shortTitle: String { self == .indefinite ? "Indefinitely" : title.replacingOccurrences(of: "For ", with: "") }
    func endDate(startingAt start: Date) -> Date? {
        switch self { case .duration(let t): start.addingTimeInterval(t); case .untilDate(let d): d; default: nil }
    }
}

struct Session: Equatable {
    var kind: SessionKind, options: SessionOptions, endDate: Date?
    let started: Date
    init(kind: SessionKind, options: SessionOptions, started: Date) {
        self.kind = kind; self.options = options; self.started = started; self.endDate = kind.endDate(startingAt: started)
    }
    func remaining(at now: Date) -> TimeInterval? { endDate.map { max(0, $0.timeIntervalSince(now)) } }
    var remaining: TimeInterval? { remaining(at: Date()) }
    var isTrigger: Bool { if case .trigger = kind { return true }; return false }
    var triggerID: UUID? { if case .trigger(let id, _) = kind { return id }; return nil }
    mutating func extend(by seconds: TimeInterval, now: Date) {
        guard let end = endDate else { return }
        let newEnd = max(end, now).addingTimeInterval(seconds); endDate = newEnd
        if case .duration = kind { kind = .duration(newEnd.timeIntervalSince(started)) }
    }
    func shouldWarnBeforeEnd(minutes: Int, now: Date) -> Bool {
        minutes > 0 && (endDate.map { $0.timeIntervalSince(now) <= Double(minutes * 60) } ?? false)
    }
}

enum AwakeSessionOption: String, CaseIterable {
    case allowDisplaySleep, preventClosedDisplaySleep, moveCursor, endOnBatteryPower, batteryThreshold
    var shortTitle: String { meta.0 }
    private var meta: (String, WritableKeyPath<SessionOptions, Bool>) {
        switch self {
        case .allowDisplaySleep: ("Allow Display Sleep", \.allowDisplaySleep)
        case .preventClosedDisplaySleep: ("Prevent Closed-Display Sleep", \.preventClosedDisplaySleep)
        case .moveCursor: ("Move Cursor When Idle", \.moveCursor)
        case .endOnBatteryPower: ("End on Battery Power", \.endOnBatteryPower)
        case .batteryThreshold: ("End on Low Battery", \.batteryThresholdEnabled)
        }
    }
    func menuTitle(_ o: SessionOptions) -> String {
        switch self {
        case .allowDisplaySleep: "Allow Display Sleep"
        case .preventClosedDisplaySleep: "Prevent Sleep When Display Is Closed"
        case .moveCursor: "Move Cursor Every \(o.moveCursorMinutes) min When Idle"
        case .endOnBatteryPower: "End Session on Battery Power"
        case .batteryThreshold: "End Session Below \(o.batteryThreshold)% Battery"
        }
    }
    func isOn(_ options: SessionOptions) -> Bool { options[keyPath: meta.1] }
    func toggled(_ options: SessionOptions) -> SessionOptions { var c = options; c[keyPath: meta.1].toggle(); return c }
}
