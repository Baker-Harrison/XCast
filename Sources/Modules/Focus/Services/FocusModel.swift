import AppKit
import Combine
import Foundation
import XCastCore
import XCastKit

enum FocusTab: String, CaseIterable { case timer = "Timer", stats = "Weekly Stats" }

@MainActor
@dynamicMemberLookup
final class FocusModel: ObservableObject {
    @Published var phase: Activity? { didSet { updateTimer() } }
    @Published var endDate: Date? { didSet { updateTimer() } }
    @Published var planned: TimeInterval = 25 * 60
    @Published var startedAt: Date?
    @Published var pausedRemaining: TimeInterval? { didSet { updateTimer() } }
    @Published var goal = "" { didSet { goalChanged() } }
    @Published var sessions: [Session] = []
    @Published var blockingProblem: String?
    @Published var pendingPrompt: Prompt?
    @Published var selectedTab: FocusTab = .timer

    var now = Date(), wantsTicks: (() -> Bool)?, lastOvertime = false
    let ticker = PassthroughSubject<Void, Never>()
    var onPrompt: ((Prompt) -> Void)?, onAttention: (() -> Void)?
    var counted = false, announced = false, ready = false
    private(set) var active = false
    var timer: Timer?, timerPhase: Double = -1, goalSave: Task<Void, Never>?, syncKind: Activity?, syncStarted: Date?
    let defaults: PreferenceStore, storage: FocusStorage?, settingsStore: SettingsStore<FocusSettings>
    static let settingsKey = "focus.settings", runningKey = "focus.running"

    init(defaults: PreferenceStore, storage: FocusStorage?, migratesLegacySettings: Bool = false) {
        self.defaults = defaults; self.storage = storage
        settingsStore = SettingsStore(key: Self.settingsKey, defaults: FocusSettings(), preferences: defaults,
                                      migrations: migratesLegacySettings ? [.legacyDomain("local.harrison.Tomato2", key: "Tomato2.Settings")] : [])
        normalizeSettings(); goal = settingsStore.value.goal; sessions = storage?.loadSessions() ?? []; restoreRunning(); ready = true
    }

    subscript<T>(dynamicMember keyPath: WritableKeyPath<FocusSettings, T>) -> T {
        get { settingsStore.value[keyPath: keyPath] }
        set { objectWillChange.send(); settingsStore.value[keyPath: keyPath] = newValue }
    }
    var showStatusItem: Bool { get { settingsStore.value.showStatusItem ?? true } set { objectWillChange.send(); settingsStore.value.showStatusItem = newValue } }
    var appearance: AppearanceMode { get { settingsStore.value.appearance ?? .system } set { objectWillChange.send(); settingsStore.value.appearance = newValue } }
    var endMode: EndMode {
        get { settingsStore.value.endMode }
        set { let old = settingsStore.value.endMode; if old != newValue { objectWillChange.send(); settingsStore.value.endMode = newValue; endModeChanged(old) } }
    }
    var blockingEnabled: Bool {
        get { settingsStore.value.blockingEnabled }
        set { if settingsStore.value.blockingEnabled != newValue { objectWillChange.send(); settingsStore.value.blockingEnabled = newValue; refreshBlocking() } }
    }
    var blockedSites: [String] {
        get { settingsStore.value.blockedSites }
        set { if settingsStore.value.blockedSites != newValue { objectWillChange.send(); settingsStore.value.blockedSites = newValue; refreshBlocking() } }
    }

    var upcoming: Activity { !self.nextIsBreak ? .tomato : (self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong ? .longBreak : .shortBreak) }
    var remaining: TimeInterval { pausedRemaining ?? (phase == nil && endMode != .syncHour ? TimeInterval(minutes(for: upcoming) * 60) : (endDate?.timeIntervalSince(now) ?? planned)) }
    var progress: Double { (phase != nil || endMode == .syncHour) ? (planned > 0 ? (remaining < 0 ? 1 : min(1, max(0, 1 - remaining / planned))) : 1) : 0 }
    var bigTime: String { ClockFormat.clock(remaining) }
    var accentIsBreak: Bool { (phase ?? (endMode == .syncHour ? .tomato : upcoming)).isBreak }
    var isOvertime: Bool { phase != nil && pausedRemaining == nil && remaining < -0.5 && endMode != .syncHour }
    var isPaused: Bool { pausedRemaining != nil }
    var controlsEnabled: Bool { endMode != .syncHour }
    var showBreakFloater: Bool { active && self.alwaysShowBreakTimer && phase?.isBreak == true && pausedRemaining == nil }
    var menuBarText: String? { (self.showMenuClock && (phase != nil || endMode == .syncHour)) ? ClockFormat.menu(remaining, hideSeconds: self.hideSeconds) : nil }
    var needsTimer: Bool { ready && active && (endMode == .syncHour || (phase != nil && pausedRemaining == nil && endDate != nil)) }

    var headerTitle: String {
        if endMode == .syncHour { return (phase?.isBreak == true) ? "Break" : "Focus" }
        guard let phase else { return "Next: \(upcoming.title) (\(minutes(for: upcoming))m)" }
        if pausedRemaining != nil { return "Paused" }
        if isOvertime { switch phase { case .tomato: return "Focus session is over"; case .shortBreak: return "Break is over"; case .longBreak: return "Long break is over" } }
        return phase.title
    }

    func minutes(for activity: Activity) -> Int { switch activity { case .tomato: self.tomatoMinutes; case .shortBreak: self.shortBreakMinutes; case .longBreak: self.longBreakMinutes } }

    func activate() {
        guard !active else { return }
        active = true
        if endMode == .syncHour { updateSync(logBoundary: false) }
        else if phase != nil, pausedRemaining == nil, let endDate, Date() >= endDate {
            if !announced { handleElapsed() } else if endMode == .ask { pendingPrompt = makePrompt(for: phase ?? .tomato) }
        }
        updateTimer(); refreshBlocking()
    }

    func deactivate() {
        defer { storage?.flush() }
        guard active else { return }
        goalSave?.cancel(); if settingsStore.value.goal != goal { settingsStore.value.goal = goal }
        storage?.saveSessions(sessions); saveRunning(); active = false; updateTimer(); blockingProblem = nil
        if HostsFile.markerIsPresent() { storage?.blocker.apply(sites: blockedSites, enabled: false) }
    }

    func start(_ activity: Activity, minutes: Int? = nil) {
        guard endMode != .syncHour else { return }
        if let phase { recordSession(kind: phase, start: startedAt, completed: counted) }
        begin(activity, minutes: minutes ?? self.minutes(for: activity))
    }

    func stop() {
        guard endMode != .syncHour else { return }
        let was = phase; if let phase { recordSession(kind: phase, start: startedAt, completed: counted) }
        phase = nil; endDate = nil; startedAt = nil; pausedRemaining = nil; counted = false; announced = false; pendingPrompt = nil
        if was?.isBreak == true { self.nextIsBreak = false }
        defaults.removeObject(forKey: Self.runningKey); refreshBlocking()
    }

    func togglePause() {
        guard endMode != .syncHour, phase != nil else { return }
        if let pr = pausedRemaining { endDate = Date().addingTimeInterval(pr); pausedRemaining = nil }
        else if let endDate { pausedRemaining = endDate.timeIntervalSince(Date()) }
        saveRunning(); refreshBlocking()
    }

    func snoozeFive() {
        guard endMode != .syncHour, phase != nil else { return }
        if let p = pausedRemaining { pausedRemaining = p + 300 } else { endDate = max(endDate ?? Date(), Date()).addingTimeInterval(300) }
        planned += 300; announced = false; pendingPrompt = nil; saveRunning()
    }

    enum PromptChoice { case primary, snooze, stop }
    func respond(_ choice: PromptChoice) {
        pendingPrompt = nil
        switch choice { case .primary: advanceAfter(phase ?? .tomato); case .snooze: snoozeFive(); case .stop: stop() }
    }

    func shouldHide(bundleID: String?, name: String?) -> Bool {
        active && phase == .tomato && pausedRemaining == nil && self.blockedApps.contains { bundleID?.caseInsensitiveCompare($0.bundleID) == .orderedSame || name?.caseInsensitiveCompare($0.name) == .orderedSame }
    }
    func rememberFloater(origin: CGPoint) { settingsStore.update { $0.floaterOriginX = origin.x; $0.floaterOriginY = origin.y } }

    private func advanceAfter(_ finished: Activity) {
        if let phase { recordSession(kind: phase, start: startedAt, completed: true) }
        let next: Activity = finished == .tomato ? ((self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong) ? .longBreak : .shortBreak) : .tomato
        begin(next, minutes: minutes(for: next))
    }

    private func updateTimer() {
        guard needsTimer, let endDate else { timer?.invalidate(); timer = nil; timerPhase = -1; return }
        let frac = endDate.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1), offset = frac < 0 ? frac + 1 : frac
        if timer != nil, abs(offset - timerPhase) < 0.01 { return }
        timer?.invalidate(); timerPhase = offset; let current = Date(); now = current
        let next = (current.timeIntervalSinceReferenceDate - offset).rounded(.up) + offset + 0.02
        timer = MainThread.repeating(every: 1, tolerance: 0.15, firstFire: Date(timeIntervalSinceReferenceDate: next)) { [weak self] in self?.tick() }
    }

    private func goalChanged() {
        guard ready else { return }
        goalSave?.cancel(); goalSave = MainThread.after(0.6) { [weak self] in if let self { self.settingsStore.value.goal = self.goal } }
    }

    private func tick() {
        now = Date(); let overtime = isOvertime
        if overtime != lastOvertime { lastOvertime = overtime; objectWillChange.send(); ticker.send() }
        else if wantsTicks?() ?? true { ticker.send() }
        if endMode == .syncHour { updateSync(logBoundary: true); return }
        if phase != nil, pausedRemaining == nil, let endDate, now >= endDate { handleElapsed() }
    }

    private func begin(_ activity: Activity, minutes: Int) {
        let mins = activity == .shortBreak ? max(0, minutes) : max(1, minutes)
        phase = activity; planned = TimeInterval(mins * 60); startedAt = Date(); pausedRemaining = nil; counted = false; announced = false; pendingPrompt = nil
        if mins == 0 {
            endDate = Date(); noteCompletion(of: activity); recordSession(kind: activity, start: startedAt, completed: true)
            phase = nil; endDate = nil; startedAt = nil; defaults.removeObject(forKey: Self.runningKey); refreshBlocking(); return
        }
        endDate = Date().addingTimeInterval(planned); saveRunning(); refreshBlocking()
    }

    private func handleElapsed() {
        guard let phase, endMode != .syncHour, !announced else { return }
        announced = true; noteCompletion(of: phase)
        if endMode != .silent || phase.isBreak { chime(for: phase) }
        switch endMode {
        case .autostart: onAttention?(); advanceAfter(phase)
        case .silent: saveRunning()
        case .ask: saveRunning(); let p = makePrompt(for: phase); pendingPrompt = p; onAttention?(); onPrompt?(p)
        case .syncHour: break
        }
    }

    private func makePrompt(for activity: Activity) -> Prompt {
        if activity == .tomato {
            let long = self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong
            return Prompt(title: "Focus session is over", detail: "You can add 5 more minutes, or take a break.", primary: long ? "Start Long Break" : "Start Break")
        }
        return Prompt(title: activity == .longBreak ? "Long break is over" : "Break is over", detail: "You can add 5 more minutes, or start the next focus session.", primary: "Start Focus")
    }

    private func noteCompletion(of activity: Activity) {
        guard !counted else { return }; counted = true
        if activity == .tomato { self.completedTomatoesInCycle += 1; self.nextIsBreak = true }
        else { if activity == .longBreak { self.completedTomatoesInCycle = 0 }; self.nextIsBreak = false }
    }

    private func recordSession(kind: Activity, start: Date?, end: Date = Date(), completed: Bool) {
        guard let start, end.timeIntervalSince(start) >= 1 else { return }
        sessions.append(Session(id: UUID(), kind: kind, start: start, end: end, goal: goal, completed: completed))
        sessions.sort { $0.start < $1.start }; storage?.saveSessions(sessions)
    }

    private func updateSync(logBoundary: Bool) {
        let slice = SyncSchedule.slice(at: now, workMinutes: self.tomatoMinutes, breakMinutes: self.shortBreakMinutes)
        if syncKind != slice.kind {
            if logBoundary, syncKind?.isBreak == true { chime(for: .shortBreak) }
            if logBoundary, let prev = syncKind { recordSession(kind: prev, start: syncStarted, end: now, completed: true) }
            syncKind = slice.kind; syncStarted = now; refreshBlocking()
        }
        let len = max(1, slice.end.timeIntervalSince(slice.start))
        if phase != slice.kind { phase = slice.kind }; if endDate != slice.end { endDate = slice.end }
        if planned != len { planned = len }; if pausedRemaining != nil { pausedRemaining = nil }; if startedAt != syncStarted { startedAt = syncStarted }
    }

    private func endModeChanged(_ old: EndMode) {
        guard ready else { return }
        if old == .syncHour, endMode != .syncHour {
            if let prev = syncKind { recordSession(kind: prev, start: syncStarted, completed: false) }
            syncKind = nil; syncStarted = nil; phase = nil; endDate = nil; startedAt = nil; pausedRemaining = nil; defaults.removeObject(forKey: Self.runningKey)
        }
        if endMode == .syncHour {
            if let phase, old != .syncHour { recordSession(kind: phase, start: startedAt, completed: counted) }
            pausedRemaining = nil; announced = false; pendingPrompt = nil; defaults.removeObject(forKey: Self.runningKey)
            if active { updateSync(logBoundary: false) }
        }
        refreshBlocking()
    }

    private func chime(for activity: Activity) { if self.playSound { NSSound(named: activity.isBreak ? "Glass" : "Ping")?.play() } }

    private func refreshBlocking() {
        guard active else { return }
        let should = blockingEnabled && phase == .tomato
        storage?.blocker.apply(sites: blockedSites, enabled: should) { [weak self] ok, msg in
            guard let self, self.active else { return }
            self.blockingProblem = (should && !ok) ? (msg ?? "Website blocking didn't start.") : nil
        }
    }

    private func normalizeSettings() {
        var v = settingsStore.value
        v.tomatoMinutes = min(180, max(1, v.tomatoMinutes)); v.shortBreakMinutes = min(120, max(0, v.shortBreakMinutes))
        v.longBreakMinutes = min(120, max(1, v.longBreakMinutes)); v.tomatoesUntilLong = min(12, max(0, v.tomatoesUntilLong))
        if v.hotkey == .controlOptionT { v.hotkey = .controlCommandT }
        if v.appearance == nil { v.appearance = .system }; if v.showStatusItem == nil { v.showStatusItem = true }
        if v != settingsStore.value { settingsStore.value = v }
    }

    private func saveRunning() {
        guard ready, endMode != .syncHour else { return }
        guard let phase else { defaults.removeObject(forKey: Self.runningKey); return }
        defaults.encode(RunningBlob(phase: phase, endDate: endDate, planned: planned, startedAt: startedAt,
                                    pausedRemaining: pausedRemaining, counted: counted, announced: announced, goal: goal), forKey: Self.runningKey)
    }

    private func restoreRunning() {
        guard endMode != .syncHour, let b = defaults.decode(RunningBlob.self, forKey: Self.runningKey) else { return }
        phase = b.phase; endDate = b.endDate; planned = b.planned; startedAt = b.startedAt
        pausedRemaining = b.pausedRemaining; counted = b.counted; announced = b.announced; if !b.goal.isEmpty { goal = b.goal }
    }
}
