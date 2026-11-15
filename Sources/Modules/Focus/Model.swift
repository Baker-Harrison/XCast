import AppKit
import Combine
import Foundation

/// What the timer is counting. The raw values are stored in sessions.json, so they keep
/// their original names ("tomato" is a focus session).
enum Activity: String, Codable, CaseIterable {
    case tomato
    case shortBreak
    case longBreak

    var isBreak: Bool { self != .tomato }

    var title: String {
        switch self {
        case .tomato: return "Focus"
        case .shortBreak: return "Break"
        case .longBreak: return "Long Break"
        }
    }
}

enum EndMode: String, Codable, CaseIterable, Identifiable {
    case ask
    case autostart
    case silent
    case syncHour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return "Ask what to do"
        case .autostart: return "Autostart next"
        case .silent: return "Silently continue"
        case .syncHour: return "Sync to hour"
        }
    }

    var detail: String {
        switch self {
        case .ask:
            return "When a session is over, an alert asks what to do next. You can extend the current session, or start a break."
        case .autostart:
            return "When a session is over, the next one starts automatically."
        case .silent:
            return "When a session ends there is no alert. Only the menu bar icon shows that the session is over and it's time for a break."
        case .syncHour:
            return "A new session starts at 0 minutes past each hour. Extending sessions, pausing and long breaks are turned off."
        }
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum HotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case controlOptionT
    case commandShiftT
    case controlCommandT
    case optionShiftT
    case none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .controlOptionT: return "⌃⌥T"
        case .commandShiftT: return "⌘⇧T"
        case .controlCommandT: return "⌃⌘T"
        case .optionShiftT: return "⌥⇧T"
        case .none: return "None"
        }
    }
}

struct Session: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: Activity
    var start: Date
    var end: Date
    var goal: String
    var completed: Bool

    var minutes: Int {
        max(1, Int((end.timeIntervalSince(start) / 60).rounded()))
    }
}

struct BlockedApp: Identifiable, Codable, Equatable {
    var id: String { bundleID }
    var bundleID: String
    var name: String
}

struct SyncSlice: Equatable {
    var kind: Activity
    var start: Date
    var end: Date
}

enum SyncSchedule {
    /// Splits each clock hour into work, break, work, break… from minute 0.
    /// A 25/5 pair lands on :00–:25, :25–:30, :30–:55, :55–:00.
    static func slice(at date: Date, workMinutes: Int, breakMinutes: Int, calendar: Calendar = .current) -> SyncSlice {
        let work = max(1, workMinutes)
        let brk = max(0, breakMinutes)
        let hourStart = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let elapsed = date.timeIntervalSince(hourStart)
        var cursor = 0.0
        while cursor < 59.999 {
            let workEnd = min(60.0, cursor + Double(work))
            if elapsed < workEnd * 60 {
                return SyncSlice(
                    kind: .tomato,
                    start: hourStart.addingTimeInterval(cursor * 60),
                    end: hourStart.addingTimeInterval(workEnd * 60)
                )
            }
            let breakEnd = min(60.0, workEnd + Double(brk))
            if brk > 0, elapsed < breakEnd * 60, breakEnd > workEnd {
                return SyncSlice(
                    kind: .shortBreak,
                    start: hourStart.addingTimeInterval(workEnd * 60),
                    end: hourStart.addingTimeInterval(breakEnd * 60)
                )
            }
            let next = brk > 0 ? breakEnd : workEnd
            if next <= cursor + 0.001 { break }
            cursor = next
        }
        return SyncSlice(kind: .tomato, start: hourStart, end: hourStart.addingTimeInterval(3600))
    }
}

/// The block XCast adds to /etc/hosts during focus sessions.
enum HostsFile {
    static let begin = "# XCAST-FOCUS-BEGIN"
    static let end = "# XCAST-FOCUS-END"
    /// Markers the standalone app used. Stripped too, so an old block never lingers.
    static let legacyBegin = "# TOMATO2-BEGIN"
    static let legacyEnd = "# TOMATO2-END"

    static func normalize(_ raw: String) -> String? {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("http://") { host.removeFirst(7) }
        if host.hasPrefix("https://") { host.removeFirst(8) }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.firstIndex(of: ":") { host = String(host[..<colon]) }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host.contains("."), host.count >= 3, host.count < 253 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard host != "localhost", !host.hasSuffix(".local"), !host.contains("..") else { return nil }
        return host
    }

    static func names(for host: String) -> [String] {
        var set: [String] = [host]
        if host.hasPrefix("www.") {
            set.append(String(host.dropFirst(4)))
        } else {
            set.append("www." + host)
        }
        var seen = Set<String>()
        return set.filter { seen.insert($0).inserted }
    }

    static func strip(_ text: String) -> String {
        var text = text
        for (open, close) in [(begin, end), (legacyBegin, legacyEnd)] {
            while true {
                guard let a = text.range(of: open) else { break }
                guard let b = text.range(of: close, range: a.upperBound..<text.endIndex) else {
                    text = String(text[..<a.lowerBound])
                    break
                }
                var cut = b.upperBound
                if cut < text.endIndex, text[cut] == "\n" {
                    cut = text.index(after: cut)
                }
                text.removeSubrange(a.lowerBound..<cut)
            }
        }
        return text
    }

    static func updated(_ original: String, sites: [String], enabled: Bool) -> String {
        var text = strip(original)
        let hosts = sites.compactMap(normalize).flatMap(names)
        var unique: [String] = []
        var seen = Set<String>()
        for host in hosts where seen.insert(host).inserted { unique.append(host) }
        guard enabled, !unique.isEmpty else {
            if text.hasSuffix("\n\n") { text.removeLast() }
            return text
        }
        if !text.hasSuffix("\n") { text.append("\n") }
        text.append("\n")
        text.append(begin)
        text.append("\n")
        text.append("# Added by XCast Focus Timer for the current focus session.\n")
        for host in unique {
            text.append("127.0.0.1 \(host)\n")
            text.append("::1 \(host)\n")
        }
        text.append(end)
        text.append("\n")
        return text
    }

    static func markerIsPresent() -> Bool {
        guard let text = try? String(contentsOfFile: "/etc/hosts", encoding: .utf8) else { return false }
        return text.contains(begin)
    }
}

enum ClockFormat {
    static func clock(_ seconds: TimeInterval) -> String {
        let overtime = seconds < -0.5
        let total = Int(abs(seconds).rounded(.down))
        let minutes = total / 60
        let secs = total % 60
        let body = String(format: "%d:%02d", minutes, secs)
        return overtime ? "+" + body : body
    }

    static func menu(_ seconds: TimeInterval, hideSeconds: Bool) -> String {
        if !hideSeconds { return clock(seconds) }
        let overtime = seconds < -0.5
        let minutes = Int((abs(seconds) / 60).rounded(.down))
        if minutes < 1 { return overtime ? "+1m" : "<1m" }
        return overtime ? "+\(minutes)m" : "\(minutes)m"
    }
}

struct Prompt: Equatable {
    var title: String
    var detail: String
    var primary: String
}

/// Stored settings. Field names match the standalone app's, so its settings decode as-is.
struct SettingsBlob: Codable {
    var tomatoMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var tomatoesUntilLong: Int
    var endMode: EndMode
    var showMenuClock: Bool
    var hideSeconds: Bool
    var alwaysShowBreakTimer: Bool
    var pinOnTop: Bool
    var playSound: Bool
    var blockingEnabled: Bool
    var blockedSites: [String]
    var blockedApps: [BlockedApp]
    var hotkey: HotkeyPreset
    var appearance: AppearanceMode?
    var goal: String
    var completedTomatoesInCycle: Int
    var nextIsBreak: Bool
    var floaterOriginX: Double?
    var floaterOriginY: Double?
    /// New in XCast: whether the module keeps its own menu bar item.
    var showStatusItem: Bool?
}

struct RunningBlob: Codable {
    var phase: Activity
    var endDate: Date?
    var planned: TimeInterval
    var startedAt: Date?
    var pausedRemaining: TimeInterval?
    var counted: Bool
    var announced: Bool
    var goal: String
}

@MainActor
final class FocusModel: ObservableObject {
    @Published var phase: Activity? { didSet { updateTimer() } }
    @Published var endDate: Date? { didSet { updateTimer() } }
    @Published var planned: TimeInterval = 25 * 60
    @Published var startedAt: Date?
    @Published var pausedRemaining: TimeInterval? { didSet { updateTimer() } }
    /// Not @Published: ticks only invalidate views when something visible needs the new time.
    var now: Date = Date()
    var wantsTicks: (() -> Bool)?
    var wantsFullRefresh: (() -> Bool)?
    /// Per-second pulse for the views that show the live time, so the rest of the UI isn't invalidated.
    let ticker = PassthroughSubject<Void, Never>()
    private var lastOvertime = false
    @Published var goal: String = "" { didSet { goalChanged() } }
    @Published var optionDown = false
    @Published var completedTomatoesInCycle = 0
    @Published var nextIsBreak = false

    @Published var tomatoMinutes = 25 { didSet { changedSettings() } }
    @Published var shortBreakMinutes = 5 { didSet { changedSettings() } }
    @Published var longBreakMinutes = 15 { didSet { changedSettings() } }
    @Published var tomatoesUntilLong = 4 { didSet { changedSettings() } }
    @Published var endMode: EndMode = .ask { didSet { endModeChanged(oldValue) } }
    @Published var showStatusItem = true { didSet { changedSettings() } }
    @Published var showMenuClock = true { didSet { changedSettings() } }
    @Published var hideSeconds = false { didSet { changedSettings() } }
    @Published var alwaysShowBreakTimer = true { didSet { changedSettings() } }
    @Published var pinOnTop = false { didSet { changedSettings() } }
    @Published var playSound = true { didSet { changedSettings() } }
    @Published var blockingEnabled = false { didSet { blockingChanged() } }
    @Published var blockedSites: [String] = [] { didSet { blockingChanged() } }
    @Published var blockedApps: [BlockedApp] = [] { didSet { changedSettings() } }
    // ⌃⌥T belongs to Window Snapping (Right Two Thirds) in XCast.
    @Published var hotkey: HotkeyPreset = .controlCommandT { didSet { changedSettings() } }
    @Published var appearance: AppearanceMode = .system { didSet { changedSettings() } }
    @Published var sessions: [Session] = []
    @Published var blockingProblem: String?
    @Published var pendingPrompt: Prompt?

    var onPrompt: ((Prompt) -> Void)?
    var onAttention: (() -> Void)?

    private var counted = false
    private var announced = false
    private var ready = false
    /// True between activate() and deactivate(): only then does the clock tick and blocking apply.
    private(set) var active = false
    private var timer: Timer?
    private var timerPhase: Double = -1
    private var goalSave: DispatchWorkItem?
    private var syncKind: Activity?
    private var syncStarted: Date?
    var floaterX: Double?
    var floaterY: Double?

    private let defaults: UserDefaults
    private let sessionsURL: URL?
    static let settingsKey = "focus.settings"
    static let runningKey = "focus.running"
    /// Where the standalone app kept its settings.
    static let legacyDomain = "local.harrison.Tomato2"
    static let legacySettingsKey = "Tomato2.Settings"

    /// Loads settings, history and any running session. Has no side effects until `activate()`.
    init(defaults: UserDefaults = .standard, sessionsURL: URL? = FocusStorage.sessionsURL) {
        self.defaults = defaults
        self.sessionsURL = sessionsURL
        let migrated = loadSettings()
        loadSessions()
        restoreRunning()
        ready = true
        if migrated { saveSettings() }
    }

    // MARK: Lifecycle

    func activate() {
        guard !active else { return }
        active = true
        if endMode == .syncHour {
            updateSync(logBoundary: false)
        } else if phase != nil, pausedRemaining == nil, let endDate, Date() >= endDate {
            if !announced {
                handleElapsed()
            } else if endMode == .ask {
                pendingPrompt = makePrompt(for: phase ?? .tomato)
            }
        }
        updateTimer()
        refreshBlocking()
    }

    /// Saves everything, stops the clock and takes the website block out of /etc/hosts.
    func deactivate() {
        defer { flushWrites() }
        guard active else { return }
        goalSave?.cancel()
        saveSettings()
        saveSessions()
        saveRunning()
        active = false
        updateTimer()
        blockingProblem = nil
        if HostsFile.markerIsPresent() {
            WebsiteBlocker.applyBlocking(sites: blockedSites, enabled: false)
        }
    }

    // MARK: Display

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

    // MARK: Actions

    func pressTop() {
        guard controlsEnabled else { return }
        if phase == .tomato {
            if pausedRemaining != nil || optionDown { togglePause() } else { stop() }
        } else {
            start(.tomato)
        }
    }

    func pressBottom() {
        guard controlsEnabled else { return }
        if let phase, phase.isBreak {
            if pausedRemaining != nil || optionDown { togglePause() } else { stop() }
        } else if phase == nil, upcoming == .longBreak {
            start(.longBreak)
        } else {
            start(.shortBreak)
        }
    }

    func startTomato() { guard controlsEnabled else { return }; start(.tomato) }
    func startShortBreak() { guard controlsEnabled else { return }; start(.shortBreak) }
    func startLongBreak() { guard controlsEnabled else { return }; start(.longBreak) }

    func start(_ activity: Activity) {
        start(activity, minutes: minutes(for: activity))
    }

    /// Starts a session of any length (from the launcher: "focus 50", "break 10").
    func start(_ activity: Activity, minutes: Int) {
        guard endMode != .syncHour else { return }
        if phase != nil { closeOpenSession(completed: counted) }
        begin(activity, minutes: minutes)
    }

    func stop() {
        guard endMode != .syncHour else { return }
        let was = phase
        if phase != nil { closeOpenSession(completed: counted) }
        phase = nil
        endDate = nil
        startedAt = nil
        pausedRemaining = nil
        counted = false
        announced = false
        pendingPrompt = nil
        if was?.isBreak == true { nextIsBreak = false }
        clearRunning()
        refreshBlocking()
    }

    func togglePause() {
        guard endMode != .syncHour, phase != nil else { return }
        if let pausedRemaining {
            endDate = Date().addingTimeInterval(pausedRemaining)
            self.pausedRemaining = nil
        } else if let endDate {
            pausedRemaining = endDate.timeIntervalSince(Date())
        }
        saveRunning()
        refreshBlocking()
    }

    func snoozeFive() {
        guard endMode != .syncHour, phase != nil else { return }
        if let paused = pausedRemaining {
            pausedRemaining = paused + 5 * 60
        } else {
            let base = max(endDate ?? Date(), Date())
            endDate = base.addingTimeInterval(5 * 60)
        }
        planned += 5 * 60
        announced = false
        pendingPrompt = nil
        saveRunning()
    }

    func respond(_ choice: PromptChoice) {
        pendingPrompt = nil
        switch choice {
        case .primary:
            let was = phase
            if phase != nil { closeOpenSession(completed: true) }
            if was == .tomato || was == nil {
                let long = tomatoesUntilLong > 0 && completedTomatoesInCycle >= tomatoesUntilLong
                begin(long ? .longBreak : .shortBreak, minutes: minutes(for: long ? .longBreak : .shortBreak))
            } else {
                begin(.tomato, minutes: tomatoMinutes)
            }
        case .snooze:
            snoozeFive()
        case .stop:
            stop()
        }
    }

    enum PromptChoice { case primary, snooze, stop }

    func shouldHide(bundleID: String?, name: String?) -> Bool {
        guard active, phase == .tomato, pausedRemaining == nil else { return false }
        for app in blockedApps {
            if let bundleID, bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame { return true }
            if let name, name.caseInsensitiveCompare(app.name) == .orderedSame { return true }
        }
        return false
    }

    // MARK: Timer

    /// The clock only needs to run while a countdown is visible. Otherwise XCast stays idle.
    private var needsTimer: Bool {
        guard ready, active else { return false }
        if endMode == .syncHour { return true }
        return phase != nil && pausedRemaining == nil && endDate != nil
    }

    /// Ticks once a second, aligned to the instant the displayed second changes
    /// (relative to `endDate`), with a little tolerance so wakeups can coalesce.
    private func updateTimer() {
        guard needsTimer, let endDate else {
            timer?.invalidate()
            timer = nil
            timerPhase = -1
            return
        }
        let fraction = endDate.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
        let offset = fraction < 0 ? fraction + 1 : fraction
        if timer != nil, abs(offset - timerPhase) < 0.01 { return }
        timer?.invalidate()
        timerPhase = offset
        let current = Date()
        now = current
        let reference = current.timeIntervalSinceReferenceDate
        let next = (reference - offset).rounded(.up) + offset + 0.02
        let fresh = Timer(fire: Date(timeIntervalSinceReferenceDate: next), interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        fresh.tolerance = 0.15
        RunLoop.main.add(fresh, forMode: .common)
        timer = fresh
    }

    private func goalChanged() {
        guard ready else { return }
        goalSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveSettings() }
        }
        goalSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func tick() {
        now = Date()
        let overtime = isOvertime
        if overtime != lastOvertime || (wantsFullRefresh?() ?? false) {
            lastOvertime = overtime
            objectWillChange.send()
        } else if wantsTicks?() ?? true {
            ticker.send()
        }
        if endMode == .syncHour {
            updateSync(logBoundary: true)
            return
        }
        guard phase != nil, pausedRemaining == nil, let endDate, now >= endDate else { return }
        handleElapsed()
    }

    private func begin(_ activity: Activity, minutes: Int) {
        let mins = activity == .shortBreak ? max(0, minutes) : max(1, minutes)
        phase = activity
        planned = TimeInterval(mins * 60)
        startedAt = Date()
        pausedRemaining = nil
        counted = false
        announced = false
        pendingPrompt = nil
        if mins == 0 {
            endDate = Date()
            noteCompletion(of: activity)
            closeOpenSession(completed: true)
            phase = nil
            endDate = nil
            startedAt = nil
            clearRunning()
            refreshBlocking()
            return
        }
        endDate = Date().addingTimeInterval(planned)
        saveRunning()
        refreshBlocking()
    }

    private func handleElapsed() {
        guard let phase else { return }
        switch endMode {
        case .syncHour:
            return
        case .autostart:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            chime(for: phase)
            let finished = phase
            closeOpenSession(completed: true)
            onAttention?()
            let next: Activity
            if finished == .tomato {
                let long = tomatoesUntilLong > 0 && completedTomatoesInCycle >= tomatoesUntilLong
                next = long ? .longBreak : .shortBreak
            } else {
                next = .tomato
            }
            begin(next, minutes: minutes(for: next))
        case .silent:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            if phase.isBreak { chime(for: phase) }
            saveRunning()
        case .ask:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            chime(for: phase)
            saveRunning()
            let prompt = makePrompt(for: phase)
            pendingPrompt = prompt
            onAttention?()
            onPrompt?(prompt)
        }
    }

    private func makePrompt(for activity: Activity) -> Prompt {
        if activity == .tomato {
            let long = tomatoesUntilLong > 0 && completedTomatoesInCycle >= tomatoesUntilLong
            return Prompt(
                title: "Focus session is over",
                detail: "You can add 5 more minutes, or take a break.",
                primary: long ? "Start Long Break" : "Start Break"
            )
        }
        let name = activity == .longBreak ? "Long break is over" : "Break is over"
        return Prompt(
            title: name,
            detail: "You can add 5 more minutes, or start the next focus session.",
            primary: "Start Focus"
        )
    }

    private func noteCompletion(of activity: Activity) {
        guard !counted else { return }
        counted = true
        if activity == .tomato {
            completedTomatoesInCycle += 1
            nextIsBreak = true
        } else if activity == .longBreak {
            completedTomatoesInCycle = 0
            nextIsBreak = false
        } else {
            nextIsBreak = false
        }
        saveSettings()
    }

    private func closeOpenSession(completed: Bool) {
        guard let phase, let startedAt else { return }
        let end = Date()
        guard end.timeIntervalSince(startedAt) >= 1 else { return }
        sessions.append(Session(id: UUID(), kind: phase, start: startedAt, end: end, goal: goal, completed: completed))
        sessions.sort { $0.start < $1.start }
        saveSessions()
    }

    private func updateSync(logBoundary: Bool) {
        let slice = SyncSchedule.slice(at: now, workMinutes: tomatoMinutes, breakMinutes: shortBreakMinutes)
        if syncKind != slice.kind {
            if logBoundary, syncKind?.isBreak == true { chime(for: .shortBreak) }
            if logBoundary, let previous = syncKind, let syncStarted {
                let end = now
                if end.timeIntervalSince(syncStarted) >= 1 {
                    sessions.append(Session(id: UUID(), kind: previous, start: syncStarted, end: end, goal: goal, completed: true))
                    sessions.sort { $0.start < $1.start }
                    saveSessions()
                }
            }
            syncKind = slice.kind
            syncStarted = now
            refreshBlocking()
        }
        let plannedLength = max(1, slice.end.timeIntervalSince(slice.start))
        if phase != slice.kind { phase = slice.kind }
        if endDate != slice.end { endDate = slice.end }
        if planned != plannedLength { planned = plannedLength }
        if pausedRemaining != nil { pausedRemaining = nil }
        if startedAt != syncStarted { startedAt = syncStarted }
    }

    private func endModeChanged(_ old: EndMode) {
        guard ready else { return }
        if old == .syncHour, endMode != .syncHour {
            if let previous = syncKind, let syncStarted, Date().timeIntervalSince(syncStarted) >= 1 {
                sessions.append(Session(id: UUID(), kind: previous, start: syncStarted, end: Date(), goal: goal, completed: false))
                saveSessions()
            }
            syncKind = nil
            syncStarted = nil
            phase = nil
            endDate = nil
            startedAt = nil
            pausedRemaining = nil
            clearRunning()
        }
        if endMode == .syncHour {
            if phase != nil, old != .syncHour { closeOpenSession(completed: counted) }
            pausedRemaining = nil
            announced = false
            pendingPrompt = nil
            clearRunning()
            if active { updateSync(logBoundary: false) }
        }
        saveSettings()
        refreshBlocking()
    }

    /// A focus session ending gets the system ping; a break ending gets three short beeps.
    func chime(for activity: Activity = .tomato) {
        guard playSound else { return }
        if activity.isBreak {
            BreakBeep.play()
        } else {
            NSSound(named: "Ping")?.play()
        }
    }

    // MARK: Blocking

    func refreshBlocking() {
        guard active else { return }
        let should = blockingEnabled && phase == .tomato
        let sites = blockedSites
        WebsiteBlocker.apply(sites: sites, enabled: should) { [weak self] ok, message in
            guard let self, self.active else { return }
            if should, !ok {
                self.blockingProblem = message ?? "Website blocking didn't start."
            } else {
                self.blockingProblem = nil
            }
        }
    }

    private func blockingChanged() {
        guard ready else { return }
        saveSettings()
        refreshBlocking()
    }

    // MARK: Persistence

    private func changedSettings() {
        guard ready else { return }
        saveSettings()
    }

    /// Returns true when the settings came from the standalone app and should be saved under XCast's keys.
    private func loadSettings() -> Bool {
        var migrated = false
        var data = defaults.data(forKey: Self.settingsKey)
        if data == nil, defaults === UserDefaults.standard,
           let legacy = UserDefaults(suiteName: Self.legacyDomain)?.data(forKey: Self.legacySettingsKey) {
            data = legacy
            migrated = true
        }
        guard let data, let blob = try? JSONDecoder().decode(SettingsBlob.self, from: data) else { return false }
        tomatoMinutes = min(180, max(1, blob.tomatoMinutes))
        shortBreakMinutes = min(120, max(0, blob.shortBreakMinutes))
        longBreakMinutes = min(120, max(1, blob.longBreakMinutes))
        tomatoesUntilLong = min(12, max(0, blob.tomatoesUntilLong))
        endMode = blob.endMode
        showMenuClock = blob.showMenuClock
        hideSeconds = blob.hideSeconds
        alwaysShowBreakTimer = blob.alwaysShowBreakTimer
        pinOnTop = blob.pinOnTop
        playSound = blob.playSound
        blockingEnabled = blob.blockingEnabled
        blockedSites = blob.blockedSites
        blockedApps = blob.blockedApps
        // Tomato 2 defaulted to ⌃⌥T, which Window Snapping uses in XCast.
        hotkey = blob.hotkey == .controlOptionT ? .controlCommandT : blob.hotkey
        appearance = blob.appearance ?? .system
        goal = blob.goal
        completedTomatoesInCycle = blob.completedTomatoesInCycle
        nextIsBreak = blob.nextIsBreak
        floaterX = blob.floaterOriginX
        floaterY = blob.floaterOriginY
        showStatusItem = blob.showStatusItem ?? true
        return migrated
    }

    func saveSettings() {
        guard ready else { return }
        let blob = SettingsBlob(
            tomatoMinutes: tomatoMinutes,
            shortBreakMinutes: shortBreakMinutes,
            longBreakMinutes: longBreakMinutes,
            tomatoesUntilLong: tomatoesUntilLong,
            endMode: endMode,
            showMenuClock: showMenuClock,
            hideSeconds: hideSeconds,
            alwaysShowBreakTimer: alwaysShowBreakTimer,
            pinOnTop: pinOnTop,
            playSound: playSound,
            blockingEnabled: blockingEnabled,
            blockedSites: blockedSites,
            blockedApps: blockedApps,
            hotkey: hotkey,
            appearance: appearance,
            goal: goal,
            completedTomatoesInCycle: completedTomatoesInCycle,
            nextIsBreak: nextIsBreak,
            floaterOriginX: floaterX,
            floaterOriginY: floaterY,
            showStatusItem: showStatusItem
        )
        if let data = try? JSONEncoder().encode(blob) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }

    func rememberFloater(origin: CGPoint) {
        floaterX = origin.x
        floaterY = origin.y
        saveSettings()
    }

    private func loadSessions() {
        guard let sessionsURL, let data = try? Data(contentsOf: sessionsURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        sessions = (try? decoder.decode([Session].self, from: data)) ?? []
    }

    /// Session history only grows, so it's encoded and written off the main thread, in order.
    private static let sessionsIO = DispatchQueue(label: "xcast.focus.sessions", qos: .utility)

    private func saveSessions() {
        guard let sessionsURL else { return }
        nonisolated(unsafe) let snapshot = sessions
        Self.sessionsIO.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: sessionsURL, options: .atomic)
            }
        }
    }

    /// Waits for queued session-history writes (Focus Timer stopping or XCast quitting).
    func flushWrites() { Self.sessionsIO.sync {} }

    private func saveRunning() {
        guard ready, endMode != .syncHour else { return }
        guard let phase else { clearRunning(); return }
        let blob = RunningBlob(
            phase: phase,
            endDate: endDate,
            planned: planned,
            startedAt: startedAt,
            pausedRemaining: pausedRemaining,
            counted: counted,
            announced: announced,
            goal: goal
        )
        if let data = try? JSONEncoder().encode(blob) {
            defaults.set(data, forKey: Self.runningKey)
        }
    }

    private func clearRunning() {
        defaults.removeObject(forKey: Self.runningKey)
    }

    private func restoreRunning() {
        guard endMode != .syncHour,
              let data = defaults.data(forKey: Self.runningKey),
              let blob = try? JSONDecoder().decode(RunningBlob.self, from: data) else { return }
        phase = blob.phase
        endDate = blob.endDate
        planned = blob.planned
        startedAt = blob.startedAt
        pausedRemaining = blob.pausedRemaining
        counted = blob.counted
        announced = blob.announced
        if !blob.goal.isEmpty { goal = blob.goal }
    }
}

enum WeekMath {
    static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        let delta = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -delta, to: start) ?? start
    }

    static func title(for monday: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let this = Self.monday(of: now, calendar: calendar)
        let last = calendar.date(byAdding: .day, value: -7, to: this) ?? this
        if calendar.isDate(monday, inSameDayAs: this) { return "This Week" }
        if calendar.isDate(monday, inSameDayAs: last) { return "Last Week" }
        let end = calendar.date(byAdding: .day, value: 6, to: monday) ?? monday
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: monday)) – \(formatter.string(from: end))"
    }
}

/// Three short beeps for the end of a break, synthesized once.
@MainActor
enum BreakBeep {
    private static let sound: NSSound? = {
        let rate = 44_100.0
        let frequency = 988.0
        let beep = 0.14
        let gap = 0.12
        var samples: [Int16] = []
        for index in 0..<3 {
            let count = Int(beep * rate)
            for n in 0..<count {
                let t = Double(n) / rate
                let attack = min(1, Double(n) / (0.008 * rate))
                let release = min(1, Double(count - n) / (0.03 * rate))
                let value = sin(2 * .pi * frequency * t) * 0.55 * attack * release
                samples.append(Int16(value * Double(Int16.max)))
            }
            if index < 2 { samples.append(contentsOf: [Int16](repeating: 0, count: Int(gap * rate))) }
        }
        var data = Data()
        func put32(_ v: UInt32) { var v = v.littleEndian; data.append(Data(bytes: &v, count: 4)) }
        func put16(_ v: UInt16) { var v = v.littleEndian; data.append(Data(bytes: &v, count: 2)) }
        let byteCount = UInt32(samples.count * 2)
        data.append(Data("RIFF".utf8)); put32(36 + byteCount)
        data.append(Data("WAVEfmt ".utf8)); put32(16)
        put16(1); put16(1); put32(UInt32(rate)); put32(UInt32(rate) * 2); put16(2); put16(16)
        data.append(Data("data".utf8)); put32(byteCount)
        for sample in samples { put16(UInt16(bitPattern: sample)) }
        return NSSound(data: data)
    }()

    static var isReady: Bool { (sound?.duration ?? 0) > 0.5 }

    static func play() {
        sound?.stop()
        sound?.play()
    }
}
