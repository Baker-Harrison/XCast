import Foundation

@MainActor
extension FocusModel {
    var upcoming: Activity {
        guard self.nextIsBreak else { return .tomato }
        if self.tomatoesUntilLong > 0, self.completedTomatoesInCycle >= self.tomatoesUntilLong { return .longBreak }
        return .shortBreak
    }

    var remaining: TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        if phase == nil, endMode != .syncHour {
            return TimeInterval(minutes(for: upcoming) * 60)
        }
        guard let endDate else { return planned }
        return endDate.timeIntervalSince(now)
    }

    var progress: Double {
        guard phase != nil || endMode == .syncHour else { return 0 }
        guard planned > 0 else { return 1 }
        if remaining < 0 { return 1 }
        return min(1, max(0, 1 - remaining / planned))
    }

    var bigTime: String { ClockFormat.clock(remaining) }

    var accentIsBreak: Bool {
        (phase ?? (endMode == .syncHour ? .tomato : upcoming)).isBreak
    }

    var isOvertime: Bool { phase != nil && pausedRemaining == nil && remaining < -0.5 && endMode != .syncHour }
    var isPaused: Bool { pausedRemaining != nil }

    var headerTitle: String {
        if endMode == .syncHour { return (phase?.isBreak == true) ? "Break" : "Focus" }
        guard let phase else { return "Next: \(upcoming.title) (\(minutes(for: upcoming))m)" }
        if pausedRemaining != nil { return "Paused" }
        if isOvertime {
            switch phase {
            case .tomato: return "Focus session is over"
            case .shortBreak: return "Break is over"
            case .longBreak: return "Long break is over"
            }
        }
        return phase.title
    }

    var controlsEnabled: Bool { endMode != .syncHour }

    var menuBarText: String? {
        guard self.showMenuClock, phase != nil || endMode == .syncHour else { return nil }
        return ClockFormat.menu(remaining, hideSeconds: self.hideSeconds)
    }

    var showBreakFloater: Bool {
        active && self.alwaysShowBreakTimer && phase?.isBreak == true && pausedRemaining == nil
    }

    func minutes(for activity: Activity) -> Int {
        switch activity {
        case .tomato: self.tomatoMinutes
        case .shortBreak: self.shortBreakMinutes
        case .longBreak: self.longBreakMinutes
        }
    }
}
