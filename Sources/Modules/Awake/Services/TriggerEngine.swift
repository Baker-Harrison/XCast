import AppKit
import Combine
import XCastKit

struct TriggerPlan: Equatable {
    var endReason: String? = nil, updatedOptions: SessionOptions? = nil, start: Trigger? = nil, suppressed: Set<UUID> = []
    static let triggersOffReason = "Triggers were turned off."
    static func noLongerMetReason(_ name: String) -> String { "Conditions for trigger “\(name)” are no longer met." }

    static func make(triggersEnabled: Bool, triggers: [Trigger], current: Session?, suppressed: Set<UUID>, matches: (Trigger) -> Bool) -> TriggerPlan {
        let active = triggers.filter(\.isActive)
        guard triggersEnabled, !active.isEmpty else { return TriggerPlan(endReason: current?.isTrigger == true ? triggersOffReason : nil, suppressed: []) }
        let matching = active.filter(matches)
        var plan = TriggerPlan(suppressed: suppressed.intersection(Set(matching.map(\.id))))
        if let current {
            guard case .trigger(let id, let name) = current.kind else { return plan }
            if let still = matching.first(where: { $0.id == id }) { if still.options != current.options { plan.updatedOptions = still.options }; return plan }
            plan.endReason = noLongerMetReason(name)
        }
        plan.start = matching.first { !plan.suppressed.contains($0.id) }
        return plan
    }
}

@MainActor
final class TriggerEngine {
    private let settings: SettingsStore<AwakePreferences>, sessions: SessionManager, readings: () -> TriggerReadings
    private let probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)?
    private var timer: Timer?, evalTask: Task<Void, Never>?, observers: [(NotificationCenter, NSObjectProtocol)] = [], settingsChanges: AnyCancellable?
    private(set) var suppressed = Set<UUID>()

    init(settings: SettingsStore<AwakePreferences>, sessions: SessionManager, readings: @escaping () -> TriggerReadings,
         probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)? = nil) {
        self.settings = settings; self.sessions = sessions; self.readings = readings; self.probeAsync = probeAsync
    }

    var isMonitoring: Bool { timer != nil }
    func stopFollowingSettings() { settingsChanges = nil; stopMonitoring() }
    func syncMonitoring() { if settings.value.hasActiveTriggers { startMonitoring() } else { stopMonitoring() }; evaluate() }
    func userEnded(_ session: Session) { if let id = session.triggerID { suppressed.insert(id) } }

    func followSettings() {
        settingsChanges = settings.changes.sink { [weak self] c in
            if c.old.triggers != c.new.triggers || c.old.triggersEnabled != c.new.triggersEnabled { self?.syncMonitoring() }
        }
        syncMonitoring()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        timer = MainThread.repeating(every: 10, tolerance: 3) { [weak self] in self?.evaluate() }
        let ws = NSWorkspace.shared.notificationCenter
        observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification].map {
            (ws, MainThread.observe($0, in: ws) { [weak self] in self?.evaluate() })
        } + [(NotificationCenter.default, MainThread.observe(NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.evaluate() })]
    }

    func stopMonitoring() {
        timer?.invalidate(); timer = nil; evalTask?.cancel(); evalTask = nil
        observers.forEach { $0.0.removeObserver($0.1) }; observers.removeAll()
    }

    func evaluate() {
        let prefs = settings.value
        guard prefs.hasActiveTriggers, let probeAsync else { apply(readings()); return }
        let needed = Set(prefs.triggers.filter(\.isActive).flatMap { $0.conditions.map(\.type) })
        let ids = needed.contains(.appRunning) ? Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) : []
        evalTask?.cancel()
        evalTask = Task { [weak self] in let snap = await probeAsync(needed, ids); if !Task.isCancelled { self?.apply(snap) } }
    }

    private func apply(_ current: TriggerReadings) {
        let prefs = settings.value
        let plan = TriggerPlan.make(triggersEnabled: prefs.triggersEnabled, triggers: prefs.triggers, current: sessions.session, suppressed: suppressed, matches: { $0.matches(current) })
        suppressed = plan.suppressed
        if let o = plan.updatedOptions { sessions.updateOptions(o) }
        if let r = plan.endReason { sessions.end(reason: r) }
        if let t = plan.start { sessions.start(.trigger(id: t.id, name: t.name), options: t.options) }
    }
}
