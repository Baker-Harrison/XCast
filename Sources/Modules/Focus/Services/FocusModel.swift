import AppKit
import Combine
import Foundation
import XCastCore
import XCastKit

enum FocusTab: String, CaseIterable {
    case timer = "Timer"
    case stats = "Weekly Stats"
}

@MainActor
@dynamicMemberLookup
final class FocusModel: ObservableObject {
    @Published var phase: Activity? { didSet { updateTimer() } }
    @Published var endDate: Date? { didSet { updateTimer() } }
    @Published var planned: TimeInterval = 25 * 60
    @Published var startedAt: Date?
    @Published var pausedRemaining: TimeInterval? { didSet { updateTimer() } }
    @Published var goal: String = "" { didSet { goalChanged() } }
    @Published var sessions: [Session] = []
    @Published var blockingProblem: String?
    @Published var pendingPrompt: Prompt?
    @Published var selectedTab: FocusTab = .timer

    var now = Date(), wantsTicks: (() -> Bool)?, lastOvertime = false
    let ticker = PassthroughSubject<Void, Never>()
    var onPrompt: ((Prompt) -> Void)?, onAttention: (() -> Void)?
    var counted = false, announced = false, ready = false
    private(set) var active = false
    var timer: Timer?, timerPhase: Double = -1, goalSave: Task<Void, Never>?
    var syncKind: Activity?, syncStarted: Date?

    let defaults: PreferenceStore
    let storage: FocusStorage?
    let settingsStore: SettingsStore<FocusSettings>
    static let settingsKey = "focus.settings"
    static let runningKey = "focus.running"
    static let legacyDomain = "local.harrison.Tomato2"
    static let legacySettingsKey = "Tomato2.Settings"

    init(defaults: PreferenceStore, storage: FocusStorage?, migratesLegacySettings: Bool = false) {
        self.defaults = defaults
        self.storage = storage
        settingsStore = SettingsStore(
            key: Self.settingsKey, defaults: FocusSettings(), preferences: defaults,
            migrations: migratesLegacySettings ? [.legacyDomain(Self.legacyDomain, key: Self.legacySettingsKey)] : []
        )
        normalizeSettings()
        goal = settingsStore.value.goal
        loadSessions()
        restoreRunning()
        ready = true
    }

    subscript<T>(dynamicMember keyPath: WritableKeyPath<FocusSettings, T>) -> T {
        get { settingsStore.value[keyPath: keyPath] }
        set { objectWillChange.send(); settingsStore.value[keyPath: keyPath] = newValue }
    }

    var showStatusItem: Bool {
        get { settingsStore.value.showStatusItem ?? true }
        set { objectWillChange.send(); settingsStore.value.showStatusItem = newValue }
    }

    var appearance: AppearanceMode {
        get { settingsStore.value.appearance ?? .system }
        set { objectWillChange.send(); settingsStore.value.appearance = newValue }
    }

    var endMode: EndMode {
        get { settingsStore.value.endMode }
        set {
            let old = settingsStore.value.endMode
            guard old != newValue else { return }
            objectWillChange.send(); settingsStore.value.endMode = newValue; endModeChanged(old)
        }
    }

    var blockingEnabled: Bool {
        get { settingsStore.value.blockingEnabled }
        set {
            guard settingsStore.value.blockingEnabled != newValue else { return }
            objectWillChange.send(); settingsStore.value.blockingEnabled = newValue; refreshBlocking()
        }
    }

    var blockedSites: [String] {
        get { settingsStore.value.blockedSites }
        set {
            guard settingsStore.value.blockedSites != newValue else { return }
            objectWillChange.send(); settingsStore.value.blockedSites = newValue; refreshBlocking()
        }
    }

    func activate() {
        guard !active else { return }
        active = true
        if endMode == .syncHour {
            updateSync(logBoundary: false)
        } else if phase != nil, pausedRemaining == nil, let endDate, Date() >= endDate {
            if !announced { handleElapsed() }
            else if endMode == .ask { pendingPrompt = makePrompt(for: phase ?? .tomato) }
        }
        updateTimer()
        refreshBlocking()
    }

    func deactivate() {
        defer { flushWrites() }
        guard active else { return }
        goalSave?.cancel()
        if settingsStore.value.goal != goal { settingsStore.value.goal = goal }
        saveSessions()
        saveRunning()
        active = false
        updateTimer()
        blockingProblem = nil
        if HostsFile.markerIsPresent() { storage?.blocker.apply(sites: blockedSites, enabled: false) }
    }

    func startTomato() { guard controlsEnabled else { return }; start(.tomato) }
    func startShortBreak() { guard controlsEnabled else { return }; start(.shortBreak) }
    func startLongBreak() { guard controlsEnabled else { return }; start(.longBreak) }
    func start(_ activity: Activity) { start(activity, minutes: minutes(for: activity)) }

    func start(_ activity: Activity, minutes: Int) {
        guard endMode != .syncHour else { return }
        if phase != nil { closeOpenSession(completed: counted) }
        begin(activity, minutes: minutes)
    }

    func stop() {
        guard endMode != .syncHour else { return }
        let was = phase
        if phase != nil { closeOpenSession(completed: counted) }
        phase = nil; endDate = nil; startedAt = nil; pausedRemaining = nil
        counted = false; announced = false; pendingPrompt = nil
        if was?.isBreak == true { self.nextIsBreak = false }
        clearRunning(); refreshBlocking()
    }

    func togglePause() {
        guard endMode != .syncHour, phase != nil else { return }
        if let pausedRemaining {
            endDate = Date().addingTimeInterval(pausedRemaining)
            self.pausedRemaining = nil
        } else if let endDate {
            pausedRemaining = endDate.timeIntervalSince(Date())
        }
        saveRunning(); refreshBlocking()
    }

    func snoozeFive() {
        guard endMode != .syncHour, phase != nil else { return }
        if let paused = pausedRemaining { pausedRemaining = paused + 5 * 60 }
        else { endDate = max(endDate ?? Date(), Date()).addingTimeInterval(5 * 60) }
        planned += 5 * 60; announced = false; pendingPrompt = nil
        saveRunning()
    }

    func respond(_ choice: PromptChoice) {
        pendingPrompt = nil
        switch choice {
        case .primary:
            let was = phase
            if phase != nil { closeOpenSession(completed: true) }
            if was == .tomato || was == nil {
                let next: Activity = (self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong) ? .longBreak : .shortBreak
                begin(next, minutes: minutes(for: next))
            } else {
                begin(.tomato, minutes: self.tomatoMinutes)
            }
        case .snooze: snoozeFive()
        case .stop: stop()
        }
    }

    enum PromptChoice { case primary, snooze, stop }

    func shouldHide(bundleID: String?, name: String?) -> Bool {
        guard active, phase == .tomato, pausedRemaining == nil else { return false }
        return self.blockedApps.contains { app in
            bundleID?.caseInsensitiveCompare(app.bundleID) == .orderedSame
                || name?.caseInsensitiveCompare(app.name) == .orderedSame
        }
    }

    var needsTimer: Bool {
        ready && active && (endMode == .syncHour || (phase != nil && pausedRemaining == nil && endDate != nil))
    }

    func updateTimer() {
        guard needsTimer, let endDate else { timer?.invalidate(); timer = nil; timerPhase = -1; return }
        let fraction = endDate.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
        let offset = fraction < 0 ? fraction + 1 : fraction
        if timer != nil, abs(offset - timerPhase) < 0.01 { return }
        timer?.invalidate(); timerPhase = offset
        let current = Date(); now = current
        let next = (current.timeIntervalSinceReferenceDate - offset).rounded(.up) + offset + 0.02
        timer = MainThread.repeating(every: 1, tolerance: 0.15, firstFire: Date(timeIntervalSinceReferenceDate: next)) { [weak self] in
            self?.tick()
        }
    }

    func goalChanged() {
        guard ready else { return }
        goalSave?.cancel()
        goalSave = MainThread.after(0.6) { [weak self] in
            guard let self else { return }
            self.settingsStore.value.goal = self.goal
        }
    }

    func tick() {
        now = Date()
        let overtime = isOvertime
        if overtime != lastOvertime {
            lastOvertime = overtime; objectWillChange.send(); ticker.send()
        } else if wantsTicks?() ?? true {
            ticker.send()
        }
        if endMode == .syncHour { updateSync(logBoundary: true); return }
        guard phase != nil, pausedRemaining == nil, let endDate, now >= endDate else { return }
        handleElapsed()
    }

    func begin(_ activity: Activity, minutes: Int) {
        let mins = activity == .shortBreak ? max(0, minutes) : max(1, minutes)
        phase = activity; planned = TimeInterval(mins * 60); startedAt = Date()
        pausedRemaining = nil; counted = false; announced = false; pendingPrompt = nil
        if mins == 0 {
            endDate = Date(); noteCompletion(of: activity); closeOpenSession(completed: true)
            phase = nil; endDate = nil; startedAt = nil
            clearRunning(); refreshBlocking()
            return
        }
        endDate = Date().addingTimeInterval(planned)
        saveRunning(); refreshBlocking()
    }

    func endModeChanged(_ old: EndMode) {
        guard ready else { return }
        if old == .syncHour, endMode != .syncHour {
            if let previous = syncKind, let syncStarted, Date().timeIntervalSince(syncStarted) >= 1 {
                sessions.append(Session(id: UUID(), kind: previous, start: syncStarted, end: Date(), goal: goal, completed: false))
                saveSessions()
            }
            syncKind = nil; syncStarted = nil; phase = nil; endDate = nil; startedAt = nil; pausedRemaining = nil
            clearRunning()
        }
        if endMode == .syncHour {
            if phase != nil, old != .syncHour { closeOpenSession(completed: counted) }
            pausedRemaining = nil; announced = false; pendingPrompt = nil
            clearRunning()
            if active { updateSync(logBoundary: false) }
        }
        refreshBlocking()
    }

    func chime(for activity: Activity = .tomato) {
        guard self.playSound else { return }
        if activity.isBreak { BreakBeep.play() } else { NSSound(named: "Ping")?.play() }
    }

    func refreshBlocking() {
        guard active else { return }
        let should = blockingEnabled && phase == .tomato
        storage?.blocker.apply(sites: blockedSites, enabled: should) { [weak self] ok, message in
            guard let self, self.active else { return }
            self.blockingProblem = (should && !ok) ? (message ?? "Website blocking didn't start.") : nil
        }
    }
}
