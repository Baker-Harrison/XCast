import AppKit
import Combine
import XCastKit

@MainActor
final class TriggerEngine {
    private let settings: SettingsStore<AwakePreferences>
    private let sessions: SessionManager
    private let readings: () -> TriggerReadings
    private let probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)?
    private var timer: Timer?
    private var evalTask: Task<Void, Never>?
    private(set) var suppressed = Set<UUID>()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var settingsChanges: AnyCancellable?

    init(settings: SettingsStore<AwakePreferences>, sessions: SessionManager,
         readings: @escaping () -> TriggerReadings,
         probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)? = nil) {
        self.settings = settings
        self.sessions = sessions
        self.readings = readings
        self.probeAsync = probeAsync
    }

    var isMonitoring: Bool { timer != nil }

    func followSettings() {
        settingsChanges = settings.changes.sink { [weak self] change in
            guard change.old.triggers != change.new.triggers || change.old.triggersEnabled != change.new.triggersEnabled else { return }
            self?.syncMonitoring()
        }
        syncMonitoring()
    }

    func stopFollowingSettings() {
        settingsChanges = nil
        stopMonitoring()
    }

    func syncMonitoring() {
        if settings.value.hasActiveTriggers { startMonitoring() } else { stopMonitoring() }
        evaluate()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        timer = MainThread.repeating(every: 10, tolerance: 3) { [weak self] in self?.evaluate() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didWakeNotification] {
            observers.append((workspace, MainThread.observe(name, in: workspace) { [weak self] in self?.evaluate() }))
        }
        observers.append((NotificationCenter.default,
                          MainThread.observe(NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.evaluate() }))
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        evalTask?.cancel()
        evalTask = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    func userEnded(_ session: Session) {
        if let id = session.triggerID { suppressed.insert(id) }
    }

    func evaluate() {
        let prefs = settings.value
        guard prefs.hasActiveTriggers, let probeAsync else {
            apply(readings())
            return
        }
        let needed = Set(prefs.triggers.filter(\.isActive).flatMap { $0.conditions.map(\.type) })
        let bundleIDs = needed.contains(.appRunning)
            ? Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            : []
        evalTask?.cancel()
        evalTask = Task { [weak self] in
            let snapshot = await probeAsync(needed, bundleIDs)
            guard !Task.isCancelled, let self else { return }
            self.apply(SnapshotReadings(snapshot))
        }
    }

    private func apply(_ current: TriggerReadings) {
        let prefs = settings.value
        let plan = TriggerPlan.make(triggersEnabled: prefs.triggersEnabled, triggers: prefs.triggers, current: sessions.session,
                                    suppressed: suppressed, matches: { $0.matches(current) })
        suppressed = plan.suppressed
        if let options = plan.updatedOptions { sessions.updateOptions(options) }
        if let reason = plan.endReason { sessions.end(reason: reason) }
        if let trigger = plan.start { sessions.start(.trigger(id: trigger.id, name: trigger.name), options: trigger.options) }
    }
}
