import Foundation
import XCastKit

@MainActor
final class AlertManager {
    private unowned let services: MonitorServices

    init(services: MonitorServices) {
        self.services = services
    }

    func start() {
        services.monitor.onSample = { [weak self] in self?.evaluate() }
    }

    func stop() {
        services.monitor.onSample = nil
    }

    func requestAuthorization() {
        guard services.context.permissions.status(of: .notifications) == .notDetermined else { return }
        services.context.permissions.request(.notifications)
    }

    private var state = AlertState()

    private func evaluate() {
        let cfg = services.config
        let m = services.monitor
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
        services.context.host.postNotification(title: title, body: body, identifier: nil)
    }
}
