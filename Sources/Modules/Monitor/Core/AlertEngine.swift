import Foundation

/// Values the alert rules read. The manager fills this from the live stores.
struct AlertInput: Sendable {
    var cpuAveragePercent: Double
    var memoryUsagePercent: Double
    var memoryPressureName: String
    var cpuTemp: Double?
    var battery: BatterySample
    var diskFreeBytes: UInt64?
    var diskName: String

    init(cpuAveragePercent: Double = 0, memoryUsagePercent: Double = 0, memoryPressureName: String = "Normal",
         cpuTemp: Double? = nil, battery: BatterySample = BatterySample(), diskFreeBytes: UInt64? = nil, diskName: String = "") {
        self.cpuAveragePercent = cpuAveragePercent
        self.memoryUsagePercent = memoryUsagePercent
        self.memoryPressureName = memoryPressureName
        self.cpuTemp = cpuTemp
        self.battery = battery
        self.diskFreeBytes = diskFreeBytes
        self.diskName = diskName
    }
}

struct AlertState: Sendable {
    var active = Set<String>()
    var lastFired: [String: Date] = [:]
}

struct AlertNotification: Equatable, Sendable {
    var title: String
    var body: String
}

/// Threshold notifications with the same hysteresis and cooldown as the menu bar app.
enum AlertEngine: Sendable {
    static let cooldown: TimeInterval = 15 * 60

    static func evaluate(alerts: AlertsConfig, unit: TempUnit, input: AlertInput, state: inout AlertState, now: Date) -> [AlertNotification] {
        var notes: [AlertNotification] = []
        func check(_ id: String, on: Bool, off: Bool, title: String, body: String) {
            if on && !state.active.contains(id) {
                state.active.insert(id)
                if let last = state.lastFired[id], now.timeIntervalSince(last) < cooldown { return }
                state.lastFired[id] = now
                notes.append(AlertNotification(title: title, body: body))
            } else if off {
                state.active.remove(id)
            }
        }

        let a = alerts
        if a.cpuEnabled {
            let avg = input.cpuAveragePercent
            check("cpu", on: avg >= a.cpuThreshold, off: avg < a.cpuThreshold - 10,
                  title: "High CPU usage", body: String(format: "CPU usage has been at %.0f%% for a while.", avg))
        }
        if a.memoryEnabled {
            let u = input.memoryUsagePercent
            check("mem", on: u >= a.memoryThreshold, off: u < a.memoryThreshold - 5,
                  title: "Memory almost full", body: String(format: "%.0f%% of memory is in use (pressure: %@).", u, input.memoryPressureName))
        }
        if a.tempEnabled, let t = input.cpuTemp {
            check("temp", on: t >= a.tempThreshold, off: t < a.tempThreshold - 5,
                  title: "CPU is running hot", body: "CPU temperature is \(Fmt.temperature(t, unit: unit)).")
        }
        let b = input.battery
        if b.present {
            let pct = b.percent * 100
            if a.batteryLowEnabled {
                check("batlow", on: !b.isPluggedIn && pct <= a.batteryLowThreshold, off: b.isPluggedIn || pct > a.batteryLowThreshold + 5,
                      title: "Battery low", body: String(format: "%.0f%% remaining.", pct))
            }
            if a.batteryFullEnabled {
                check("batfull", on: b.isPluggedIn && pct >= 100, off: pct < 95,
                      title: "Battery charged", body: "Your battery is fully charged.")
            }
        }
        if a.diskEnabled, let free = input.diskFreeBytes {
            let freeGB = Double(free) / 1_000_000_000
            check("disk", on: freeGB < a.diskFreeThresholdGB, off: freeGB > a.diskFreeThresholdGB * 1.2,
                  title: "Startup disk almost full", body: "Only \(Fmt.bytes(free)) free on \(input.diskName).")
        }
        return notes
    }
}
