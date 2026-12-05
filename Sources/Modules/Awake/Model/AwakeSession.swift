import Foundation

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
        case .indefinite: "Indefinitely"
        case .duration(let t): "For \(AwakeFormat.duration(t))"
        case .untilDate(let d): "Until \(AwakeFormat.dateTime(d))"
        case .whileApp(_, let name): "While \(name) is running"
        case .whileDownloading(let path): "While “\((path as NSString).lastPathComponent)” downloads"
        case .trigger(_, let name): "Trigger: \(name)"
        }
    }

    var shortTitle: String {
        self == .indefinite ? "Indefinitely" : title.replacingOccurrences(of: "For ", with: "")
    }

    func endDate(startingAt start: Date) -> Date? {
        switch self {
        case .duration(let t): start.addingTimeInterval(t)
        case .untilDate(let d): d
        default: nil
        }
    }
}

struct Session: Equatable {
    var kind: SessionKind
    var options: SessionOptions
    let started: Date
    var endDate: Date?

    init(kind: SessionKind, options: SessionOptions, started: Date) {
        self.kind = kind
        self.options = options
        self.started = started
        self.endDate = kind.endDate(startingAt: started)
    }

    func remaining(at now: Date) -> TimeInterval? { endDate.map { max(0, $0.timeIntervalSince(now)) } }
    var remaining: TimeInterval? { remaining(at: Date()) }
    var isTrigger: Bool { if case .trigger = kind { return true }; return false }
    var triggerID: UUID? { if case .trigger(let id, _) = kind { return id }; return nil }

    mutating func extend(by seconds: TimeInterval, now: Date) {
        guard let end = endDate else { return }
        let newEnd = max(end, now).addingTimeInterval(seconds)
        endDate = newEnd
        if case .duration = kind { kind = .duration(newEnd.timeIntervalSince(started)) }
    }

    func shouldWarnBeforeEnd(minutes: Int, now: Date) -> Bool {
        guard minutes > 0, let end = endDate else { return false }
        return end.timeIntervalSince(now) <= Double(minutes * 60)
    }
}

enum AwakeSessionOption: String, CaseIterable {
    case allowDisplaySleep, preventClosedDisplaySleep, moveCursor, endOnBatteryPower, batteryThreshold

    var shortTitle: String {
        switch self {
        case .allowDisplaySleep: "Allow Display Sleep"
        case .preventClosedDisplaySleep: "Prevent Closed-Display Sleep"
        case .moveCursor: "Move Cursor When Idle"
        case .endOnBatteryPower: "End on Battery Power"
        case .batteryThreshold: "End on Low Battery"
        }
    }

    func menuTitle(_ options: SessionOptions) -> String {
        switch self {
        case .allowDisplaySleep: "Allow Display Sleep"
        case .preventClosedDisplaySleep: "Prevent Sleep When Display Is Closed"
        case .moveCursor: "Move Cursor Every \(options.moveCursorMinutes) min When Idle"
        case .endOnBatteryPower: "End Session on Battery Power"
        case .batteryThreshold: "End Session Below \(options.batteryThreshold)% Battery"
        }
    }

    private var keyPath: WritableKeyPath<SessionOptions, Bool> {
        switch self {
        case .allowDisplaySleep: \.allowDisplaySleep
        case .preventClosedDisplaySleep: \.preventClosedDisplaySleep
        case .moveCursor: \.moveCursor
        case .endOnBatteryPower: \.endOnBatteryPower
        case .batteryThreshold: \.batteryThresholdEnabled
        }
    }

    func isOn(_ options: SessionOptions) -> Bool { options[keyPath: keyPath] }

    func toggled(_ options: SessionOptions) -> SessionOptions {
        var copy = options
        copy[keyPath: keyPath].toggle()
        return copy
    }
}
