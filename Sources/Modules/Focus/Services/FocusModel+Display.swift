import AppKit
import XCastKit
import Combine
import Foundation

@MainActor
extension FocusModel {
    var upcoming: Activity {
        guard nextIsBreak else { return .tomato }
        if tomatoesUntilLong > 0, completedTomatoesInCycle >= tomatoesUntilLong { return .longBreak }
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
        let kind = phase ?? (endMode == .syncHour ? .tomato : upcoming)
        return kind.isBreak
    }

    var isOvertime: Bool { phase != nil && pausedRemaining == nil && remaining < -0.5 && endMode != .syncHour }

    var isPaused: Bool { pausedRemaining != nil }

    var headerTitle: String {
        if endMode == .syncHour {
            return (phase?.isBreak == true) ? "Break" : "Focus"
        }
        guard let phase else {
            return "Next: \(upcoming.title) (\(minutes(for: upcoming))m)"
        }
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

    var topButtonTitle: String {
        if endMode == .syncHour { return "Start Focus" }
        if phase == .tomato {
            if pausedRemaining != nil { return "Resume" }
            if optionDown { return "Pause" }
            return "Stop"
        }
        return "Start Focus"
    }

    var bottomButtonTitle: String {
        if endMode == .syncHour { return "Start Break" }
        if let phase, phase.isBreak {
            if pausedRemaining != nil { return "Resume" }
            if optionDown { return "Pause" }
            return "Stop"
        }
        if phase == nil, upcoming == .longBreak { return "Start Long Break" }
        return "Start Break"
    }

    var controlsEnabled: Bool { endMode != .syncHour }

    var menuBarText: String? {
        guard showMenuClock, phase != nil || endMode == .syncHour else { return nil }
        return ClockFormat.menu(remaining, hideSeconds: hideSeconds)
    }

    var showBreakFloater: Bool {
        guard active, alwaysShowBreakTimer, let phase, phase.isBreak, pausedRemaining == nil else { return false }
        return true
    }

    func minutes(for activity: Activity) -> Int {
        switch activity {
        case .tomato: return tomatoMinutes
        case .shortBreak: return shortBreakMinutes
        case .longBreak: return longBreakMinutes
        }
    }
}
