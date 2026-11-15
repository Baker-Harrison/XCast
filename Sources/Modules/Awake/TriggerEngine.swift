import AppKit

extension TriggerCondition {
    @MainActor
    func isSatisfied(_ ctx: ProbeContext) -> Bool {
        let result: Bool
        switch type {
        case .appRunning: result = !text.isEmpty && ctx.runningBundleIDs.contains(text)
        case .powerAdapter: result = ctx.power.onAC
        case .batteryAbove: result = (ctx.power.batteryPercent ?? 100) > number
        case .externalDisplay: result = ctx.externalDisplay
        case .wifi: result = !text.isEmpty && ctx.ssid == text
        case .audioPlaying: result = ctx.audioPlaying
        case .usbDevice:
            let needle = text.lowercased()
            result = !needle.isEmpty && ctx.usbDevices.contains { $0.lowercased().contains(needle) }
        case .schedule:
            let cal = Calendar.current
            let c = cal.dateComponents([.weekday, .hour, .minute], from: ctx.now)
            let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let inWindow = startMinutes <= endMinutes
                ? (minute >= startMinutes && minute < endMinutes)
                : (minute >= startMinutes || minute < endMinutes)   // overnight window
            // For overnight windows, the early-morning part belongs to the previous day.
            var day = c.weekday ?? 1
            if startMinutes > endMinutes && minute < endMinutes { day = day == 1 ? 7 : day - 1 }
            result = inWindow && weekdays.contains(day)
        }
        return negate ? !result : result
    }
}

extension Trigger {
    @MainActor
    func matches(_ ctx: ProbeContext) -> Bool {
        enabled && !conditions.isEmpty && conditions.allSatisfy { $0.isSatisfied(ctx) }
    }
}

@MainActor
final class TriggerEngine {
    static let shared = TriggerEngine()
    private var timer: Timer?
    /// Triggers the user manually ended; they stay quiet until their conditions stop matching.
    private var suppressed = Set<UUID>()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var isMonitoring: Bool { timer != nil }

    func startMonitoring() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        timer?.tolerance = 3
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification] {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluate() }
            }
            observers.append((nc, token))
        }
        let token = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        observers.append((NotificationCenter.default, token))
        evaluate()
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        suppressed.removeAll()
    }

    func userEndedTriggerSession(_ id: UUID) { suppressed.insert(id) }

    func evaluate() {
        let prefs = Settings.shared.prefs
        let sessions = SessionManager.shared

        guard prefs.triggersEnabled else {
            if sessions.session?.isTrigger == true { sessions.end(reason: "Triggers were turned off.") }
            suppressed.removeAll()
            return
        }

        let ctx = ProbeContext()
        let matching = prefs.triggers.filter { $0.matches(ctx) }
        let matchingIDs = Set(matching.map(\.id))
        suppressed.formIntersection(matchingIDs)

        if let current = sessions.session {
            guard case .trigger(let id, let name) = current.kind else { return }  // never override manual sessions
            if matchingIDs.contains(id) {
                // Keep options in sync if the trigger was edited.
                if let t = matching.first(where: { $0.id == id }), t.options != current.options {
                    sessions.updateOptions(t.options)
                }
                return
            }
            sessions.end(reason: "Conditions for trigger “\(name)” are no longer met.")
        }

        if let t = matching.first(where: { !suppressed.contains($0.id) }) {
            sessions.start(.trigger(id: t.id, name: t.name), options: t.options)
        }
    }
}
