import Foundation
import XCastKit

struct AlertInput: Sendable {
    var cpuAveragePercent = 0.0, memoryUsagePercent = 0.0, memoryPressureName = "Normal"
    var cpuTemp: Double? = nil, battery = BatterySample(), diskFreeBytes: UInt64? = nil, diskName = ""
}
struct AlertState: Sendable { var active = Set<String>(); var lastFired: [String: Date] = [:] }
struct AlertNotification: Equatable, Sendable { var title: String, body: String }

enum AlertEngine: Sendable {
    static let cooldown: TimeInterval = 15 * 60

    static func evaluate(alerts a: AlertsConfig, unit: TempUnit, input: AlertInput, state: inout AlertState, now: Date) -> [AlertNotification] {
        var notes: [AlertNotification] = []
        func check(_ id: String, on: Bool, off: Bool, _ title: String, _ body: String) {
            if on && !state.active.contains(id) {
                state.active.insert(id)
                if let last = state.lastFired[id], now.timeIntervalSince(last) < cooldown { return }
                state.lastFired[id] = now; notes.append(AlertNotification(title: title, body: body))
            } else if off { state.active.remove(id) }
        }
        if a.cpuEnabled {
            check("cpu", on: input.cpuAveragePercent >= a.cpuThreshold, off: input.cpuAveragePercent < a.cpuThreshold - 10,
                  "High CPU usage", String(format: "CPU usage has been at %.0f%% for a while.", input.cpuAveragePercent))
        }
        if a.memoryEnabled {
            check("mem", on: input.memoryUsagePercent >= a.memoryThreshold, off: input.memoryUsagePercent < a.memoryThreshold - 5,
                  "Memory almost full", String(format: "%.0f%% of memory is in use (pressure: %@).", input.memoryUsagePercent, input.memoryPressureName))
        }
        if a.tempEnabled, let t = input.cpuTemp {
            check("temp", on: t >= a.tempThreshold, off: t < a.tempThreshold - 5,
                  "CPU is running hot", "CPU temperature is \(Fmt.temperature(t, unit: unit)).")
        }
        if input.battery.present {
            let b = input.battery, pct = b.percent * 100
            if a.batteryLowEnabled { check("batlow", on: !b.isPluggedIn && pct <= a.batteryLowThreshold, off: b.isPluggedIn || pct > a.batteryLowThreshold + 5, "Battery low", String(format: "%.0f%% remaining.", pct)) }
            if a.batteryFullEnabled { check("batfull", on: b.isPluggedIn && pct >= 100, off: pct < 95, "Battery charged", "Your battery is fully charged.") }
        }
        if a.diskEnabled, let free = input.diskFreeBytes {
            let freeGB = Double(free) / 1_000_000_000
            check("disk", on: freeGB < a.diskFreeThresholdGB, off: freeGB > a.diskFreeThresholdGB * 1.2,
                  "Startup disk almost full", "Only \(Fmt.bytes(free)) free on \(input.diskName).")
        }
        return notes
    }
}

@MainActor
final class AlertManager {
    private unowned let services: MonitorServices
    private var state = AlertState()
    init(services: MonitorServices) { self.services = services }
    func start() { services.monitor.onSample = { [weak self] in self?.evaluate() } }
    func stop() { services.monitor.onSample = nil }
    func requestAuthorization() { if services.context.permissions.status(of: .notifications) == .notDetermined { services.context.permissions.request(.notifications) } }
    func send(title: String, body: String) { services.context.host.postNotification(title: title, body: body, identifier: nil) }

    private func evaluate() {
        let cfg = services.config, s = services.monitor.shadow, root = s.disk.volume(for: nil)
        let input = AlertInput(cpuAveragePercent: s.cpuTotal.average(last: 5) * 100, memoryUsagePercent: s.memory.usage * 100,
                               memoryPressureName: s.memory.pressureName, cpuTemp: s.sensors.cpu, battery: s.battery,
                               diskFreeBytes: root?.available, diskName: root?.name ?? "")
        for note in AlertEngine.evaluate(alerts: cfg.alerts, unit: cfg.tempUnit, input: input, state: &state, now: Date()) {
            send(title: note.title, body: note.body)
        }
    }
}
