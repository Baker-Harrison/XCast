import AppKit
import XCastKit
import Combine
import Foundation

@MainActor
final class FocusModel: ObservableObject {
    @Published var phase: Activity? { didSet { updateTimer() } }
    @Published var endDate: Date? { didSet { updateTimer() } }
    @Published var planned: TimeInterval = 25 * 60
    @Published var startedAt: Date?
    @Published var pausedRemaining: TimeInterval? { didSet { updateTimer() } }
    var now: Date = Date()
    var wantsTicks: (() -> Bool)?
    var wantsFullRefresh: (() -> Bool)?
    let ticker = PassthroughSubject<Void, Never>()
    var lastOvertime = false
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
    @Published var hotkey: HotkeyPreset = .controlCommandT { didSet { changedSettings() } }
    @Published var appearance: AppearanceMode = .system { didSet { changedSettings() } }
    @Published var sessions: [Session] = []
    @Published var blockingProblem: String?
    @Published var pendingPrompt: Prompt?

    var onPrompt: ((Prompt) -> Void)?
    var onAttention: (() -> Void)?

    var counted = false
    var announced = false
    var ready = false
    private(set) var active = false
    var timer: Timer?
    var timerPhase: Double = -1
    var goalSave: Task<Void, Never>?
    var syncKind: Activity?
    var syncStarted: Date?
    var floaterX: Double?
    var floaterY: Double?

    let defaults: PreferenceStore
    let sessionsURL: URL?
    static let settingsKey = "focus.settings"
    static let runningKey = "focus.running"
    static let legacyDomain = "local.harrison.Tomato2"
    static let legacySettingsKey = "Tomato2.Settings"

    init(defaults: PreferenceStore = .standard, sessionsURL: URL? = FocusStorage.sessionsURL) {
        self.defaults = defaults
        self.sessionsURL = sessionsURL
        let migrated = loadSettings()
        loadSessions()
        restoreRunning()
        ready = true
        if migrated { saveSettings() }
    }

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

    var needsTimer: Bool {
        guard ready, active else { return false }
        if endMode == .syncHour { return true }
        return phase != nil && pausedRemaining == nil && endDate != nil
    }

    func updateTimer() {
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
        timer = MainThread.repeating(every: 1, tolerance: 0.15, firstFire: Date(timeIntervalSinceReferenceDate: next)) { [weak self] in
            self?.tick()
        }
    }

    func goalChanged() {
        guard ready else { return }
        goalSave?.cancel()
        goalSave = MainThread.after(0.6) { [weak self] in self?.saveSettings() }
    }

    func tick() {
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

    func begin(_ activity: Activity, minutes: Int) {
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

    func handleElapsed() {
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

    func makePrompt(for activity: Activity) -> Prompt {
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

    func noteCompletion(of activity: Activity) {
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

    func closeOpenSession(completed: Bool) {
        guard let phase, let startedAt else { return }
        let end = Date()
        guard end.timeIntervalSince(startedAt) >= 1 else { return }
        sessions.append(Session(id: UUID(), kind: phase, start: startedAt, end: end, goal: goal, completed: completed))
        sessions.sort { $0.start < $1.start }
        saveSessions()
    }

    func updateSync(logBoundary: Bool) {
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

    func endModeChanged(_ old: EndMode) {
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

    func chime(for activity: Activity = .tomato) {
        guard playSound else { return }
        if activity.isBreak {
            BreakBeep.play()
        } else {
            NSSound(named: "Ping")?.play()
        }
    }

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

    func blockingChanged() {
        guard ready else { return }
        saveSettings()
        refreshBlocking()
    }

    func changedSettings() {
        guard ready else { return }
        saveSettings()
    }

}
