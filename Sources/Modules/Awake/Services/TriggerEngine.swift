import AppKit
import Combine
import XCastKit

@MainActor
final class TriggerEngine {
    private let settings: SettingsStore<AwakePreferences>
    private let sessions: SessionManager
    private let readings: () -> TriggerReadings
    private var timer: Timer?
    private(set) var suppressed = Set<UUID>()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var settingsChanges: AnyCancellable?

    init(settings: SettingsStore<AwakePreferences>, sessions: SessionManager, readings: @escaping () -> TriggerReadings) {
        self.settings = settings
        self.sessions = sessions
        self.readings = readings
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
        if settings.value.hasActiveTriggers {
            startMonitoring()
            evaluate()
        } else {
            stopMonitoring()
            evaluate()
        }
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
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    func userEnded(_ session: Session) {
        if let id = session.triggerID { suppressed.insert(id) }
    }

    func evaluate() {
        let prefs = settings.value
        let current = readings()
        let plan = TriggerPlan.make(triggersEnabled: prefs.triggersEnabled, triggers: prefs.triggers, current: sessions.session,
                                    suppressed: suppressed, matches: { $0.matches(current) })
        suppressed = plan.suppressed
        if let options = plan.updatedOptions { sessions.updateOptions(options) }
        if let reason = plan.endReason { sessions.end(reason: reason) }
        if let trigger = plan.start { sessions.start(.trigger(id: trigger.id, name: trigger.name), options: trigger.options) }
    }
}
