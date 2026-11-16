import Foundation
import UserNotifications

/// Threshold-based notifications with hysteresis and cooldowns.
@MainActor
final class AlertManager {
    static let shared = AlertManager()
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    func start() {
        Monitor.shared.onSample = { [weak self] in self?.evaluate() }
    }

    func stop() {
        Monitor.shared.onSample = nil
    }

    func requestAuthorization() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private var state = AlertState()

    private func evaluate() {
        let cfg = AppSettings.shared.config
        let m = Monitor.shared
        let root = m.disk.sample.volume(for: nil)
        let input = AlertInput(
            cpuAveragePercent: m.cpu.total.average(last: 5) * 100,
            memoryUsagePercent: m.memory.sample.usage * 100,
            memoryPressureName: m.memory.sample.pressureName,
            cpuTemp: m.sensors.sample.cpu,
            battery: m.battery.sample,
            diskFreeBytes: root?.available,
            diskName: root?.name ?? ""
        )
        let notes = AlertEngine.evaluate(alerts: cfg.alerts, unit: cfg.tempUnit, input: input, state: &state, now: Date())
        for note in notes { send(title: note.title, body: note.body) }
    }

    func send(title: String, body: String) {
        guard canNotify else { NSLog("[XCast System Monitor alert] %@ — %@", title, body); return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
