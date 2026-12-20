import AppKit
import Carbon.HIToolbox
import Foundation
import XCastKit

enum ClockFormat {
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(abs(seconds).rounded(.down)), body = String(format: "%d:%02d", total / 60, total % 60)
        return seconds < -0.5 ? "+" + body : body
    }
    static func menu(_ seconds: TimeInterval, hideSeconds: Bool) -> String {
        guard hideSeconds else { return clock(seconds) }
        let over = seconds < -0.5, m = Int((abs(seconds) / 60).rounded(.down))
        return m < 1 ? (over ? "+1m" : "<1m") : (over ? "+\(m)m" : "\(m)m")
    }
}

enum Activity: String, Codable, CaseIterable {
    case tomato, shortBreak, longBreak
    var isBreak: Bool { self != .tomato }
    var title: String { switch self { case .tomato: "Focus"; case .shortBreak: "Break"; case .longBreak: "Long Break" } }
}

enum EndMode: String, Codable, CaseIterable, Identifiable {
    case ask, autostart, silent, syncHour
    var id: String { rawValue }
    var title: String { switch self { case .ask: "Ask what to do"; case .autostart: "Autostart next"; case .silent: "Silently continue"; case .syncHour: "Sync to hour" } }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var nsAppearance: NSAppearance? { switch self { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) } }
}

enum HotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case controlOptionT, commandShiftT, controlCommandT, optionShiftT, none
    var id: String { rawValue }
    var label: String { switch self { case .controlOptionT: "⌃⌥T"; case .commandShiftT: "⌘⇧T"; case .controlCommandT: "⌃⌘T"; case .optionShiftT: "⌥⇧T"; case .none: "None" } }
    var combo: HotKeyCombo? {
        let k = UInt32(kVK_ANSI_T)
        switch self {
        case .controlOptionT: return HotKeyCombo(keyCode: k, carbonModifiers: UInt32(controlKey | optionKey))
        case .commandShiftT: return HotKeyCombo(keyCode: k, carbonModifiers: UInt32(cmdKey | shiftKey))
        case .controlCommandT: return HotKeyCombo(keyCode: k, carbonModifiers: UInt32(controlKey | cmdKey))
        case .optionShiftT: return HotKeyCombo(keyCode: k, carbonModifiers: UInt32(optionKey | shiftKey))
        case .none: return nil
        }
    }
}

struct Session: Identifiable, Codable, Equatable {
    var id: UUID, kind: Activity, start: Date, end: Date, goal: String, completed: Bool
    var minutes: Int { max(1, Int((end.timeIntervalSince(start) / 60).rounded())) }
}

struct BlockedApp: Identifiable, Codable, Equatable { var id: String { bundleID }; var bundleID: String, name: String }
struct SyncSlice: Equatable { var kind: Activity, start: Date, end: Date }
struct Prompt: Equatable { var title: String, detail: String, primary: String }

struct FocusSettings: Codable, Equatable {
    var tomatoMinutes = 25, shortBreakMinutes = 5, longBreakMinutes = 15, tomatoesUntilLong = 4
    var endMode = EndMode.ask, showMenuClock = true, hideSeconds = false, alwaysShowBreakTimer = true, playSound = true
    var blockingEnabled = false, blockedSites: [String] = [], blockedApps: [BlockedApp] = []
    var hotkey = HotkeyPreset.controlCommandT, appearance: AppearanceMode? = .system
    var goal = "", completedTomatoesInCycle = 0, nextIsBreak = false
    var floaterOriginX: Double?, floaterOriginY: Double?, showStatusItem: Bool? = true
}

struct RunningBlob: Codable {
    var phase: Activity, endDate: Date?, planned: TimeInterval, startedAt: Date?
    var pausedRemaining: TimeInterval?, counted: Bool, announced: Bool, goal: String
}

enum SyncSchedule {
    static func slice(at date: Date, workMinutes: Int, breakMinutes: Int, calendar: Calendar = .current) -> SyncSlice {
        let work = max(1, workMinutes), brk = max(0, breakMinutes)
        let hourStart = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let elapsed = date.timeIntervalSince(hourStart)
        var cursor = 0.0
        while cursor < 59.999 {
            let workEnd = min(60.0, cursor + Double(work))
            if elapsed < workEnd * 60 { return SyncSlice(kind: .tomato, start: hourStart.addingTimeInterval(cursor * 60), end: hourStart.addingTimeInterval(workEnd * 60)) }
            let breakEnd = min(60.0, workEnd + Double(brk))
            if brk > 0, elapsed < breakEnd * 60, breakEnd > workEnd { return SyncSlice(kind: .shortBreak, start: hourStart.addingTimeInterval(workEnd * 60), end: hourStart.addingTimeInterval(breakEnd * 60)) }
            let next = brk > 0 ? breakEnd : workEnd
            if next <= cursor + 0.001 { break }; cursor = next
        }
        return SyncSlice(kind: .tomato, start: hourStart, end: hourStart.addingTimeInterval(3600))
    }
}

enum WeekMath {
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MMM d"; return f }()
    static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: start) + 5) % 7), to: start) ?? start
    }
    static func title(for monday: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let this = Self.monday(of: now, calendar: calendar), last = calendar.date(byAdding: .day, value: -7, to: this) ?? this
        if calendar.isDate(monday, inSameDayAs: this) { return "This Week" }
        if calendar.isDate(monday, inSameDayAs: last) { return "Last Week" }
        return "\(fmt.string(from: monday)) – \(fmt.string(from: calendar.date(byAdding: .day, value: 6, to: monday) ?? monday))"
    }
}

struct FocusStatsSummary {
    struct DayBucket { let date: Date, minutes: Int, isToday: Bool }
    let todayCount, weekSessionCount, weekMinutes, maxDayMinutes: Int
    let days: [DayBucket]
    init(sessions: [Session], weekStart: Date, calendar: Calendar = .current) {
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        var dm = Array(repeating: 0, count: 7), tc = 0, wsc = 0, wm = 0
        for s in sessions where s.kind == .tomato {
            let mins = s.minutes
            if calendar.isDateInToday(s.start) { tc += 1 }
            if s.start >= weekStart, s.start < weekEnd {
                wsc += 1; wm += mins
                if let o = calendar.dateComponents([.day], from: weekStart, to: calendar.startOfDay(for: s.start)).day, (0..<7).contains(o) { dm[o] += mins }
            }
        }
        todayCount = tc; weekSessionCount = wsc; weekMinutes = wm; maxDayMinutes = max(60, dm.max() ?? 60)
        days = (0..<7).compactMap { o in calendar.date(byAdding: .day, value: o, to: weekStart).map { DayBucket(date: $0, minutes: dm[o], isToday: calendar.isDateInToday($0)) } }
    }
}
