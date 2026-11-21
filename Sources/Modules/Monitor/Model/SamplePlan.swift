import Foundation

struct SamplePlan: Equatable, Sendable {
    var cpu = false
    var memory = false
    var gpu = false
    var disk = false
    var volumes = false
    var network = false
    var wifi = false
    var sensors: SensorsReader.Detail? = nil
    var battery: BatteryReader.Detail? = nil
    var processes = false

    var needsSample: Bool {
        cpu || memory || gpu || disk || network || sensors != nil || battery != nil || processes
    }
}

struct SampleContext: Equatable, Sendable {
    var sampleEverything: Bool
    var labelVisible: Bool
    var metrics: [MenuMetric]
    var alerts: AlertsConfig
    var dropdownOpen: Bool
    var enabled: Set<ModuleKind>
    var expanded: Set<ModuleKind>
    var slowDue: Bool
    var hasBattery: Bool

    init(sampleEverything: Bool = false, labelVisible: Bool = true, metrics: [MenuMetric] = [],
         alerts: AlertsConfig = AlertsConfig(), dropdownOpen: Bool = false, enabled: Set<ModuleKind> = [],
         expanded: Set<ModuleKind> = [], slowDue: Bool = false, hasBattery: Bool = false) {
        self.sampleEverything = sampleEverything
        self.labelVisible = labelVisible
        self.metrics = metrics
        self.alerts = alerts
        self.dropdownOpen = dropdownOpen
        self.enabled = enabled
        self.expanded = expanded
        self.slowDue = slowDue
        self.hasBattery = hasBattery
    }
}

func makeSamplePlan(_ c: SampleContext) -> SamplePlan {
    if c.sampleEverything {
        return SamplePlan(cpu: true, memory: true, gpu: true, disk: true, volumes: true, network: true, wifi: true,
                          sensors: .full, battery: c.hasBattery ? .full : nil, processes: true)
    }
    let metrics = c.labelVisible ? Set(c.metrics) : []
    let a = c.alerts
    func showing(_ kind: ModuleKind) -> Bool { c.dropdownOpen && c.enabled.contains(kind) }
    func expanded(_ kind: ModuleKind) -> Bool { showing(kind) && c.expanded.contains(kind) }

    var p = SamplePlan()
    p.cpu = metrics.contains(.cpu) || a.cpuEnabled || showing(.cpu)
    p.memory = metrics.contains(.memory) || a.memoryEnabled || showing(.memory)
    p.gpu = metrics.contains(.gpu) || showing(.gpu)
    p.disk = metrics.contains(.disk) || showing(.disk) || (a.diskEnabled && c.slowDue)
    p.volumes = p.disk
    p.network = metrics.contains(.network) || showing(.network)
    p.wifi = showing(.network)
    p.processes = expanded(.cpu) || expanded(.memory)

    if expanded(.sensors) {
        p.sensors = .full
    } else if showing(.sensors) || expanded(.cpu) || expanded(.gpu) || expanded(.disk) || expanded(.battery)
                || metrics.contains(.cpuTemp) || metrics.contains(.gpuTemp) || metrics.contains(.fan)
                || metrics.contains(.power) || a.tempEnabled {
        p.sensors = .summary
    }

    if c.hasBattery {
        if showing(.battery) || metrics.contains(.battery) {
            p.battery = expanded(.battery) ? .full : .basic
        } else if (a.batteryLowEnabled || a.batteryFullEnabled) && c.slowDue {
            p.battery = .basic
        }
    }
    return p
}

func alertsNeedPublish(plan: SamplePlan, alerts: AlertsConfig) -> Bool {
    (alerts.cpuEnabled && plan.cpu)
        || (alerts.memoryEnabled && plan.memory)
        || (alerts.tempEnabled && plan.sensors != nil)
        || ((alerts.batteryLowEnabled || alerts.batteryFullEnabled) && plan.battery != nil)
        || (alerts.diskEnabled && plan.disk)
}

enum SamplerTiming: Sendable {
    static func interval(_ requested: Double) -> Double { max(0.5, requested) }
    static let launcherInterval: TimeInterval = 1
    static func interval(_ requested: Double, launcherViewing: Bool) -> Double {
        let base = interval(requested)
        return launcherViewing ? min(base, launcherInterval) : base
    }
    static func tolerance(_ interval: Double) -> Double { interval * 0.25 }
    static let reopenFreshness: TimeInterval = 1
    static let pingInterval: TimeInterval = 10
    static let nettopInterval: TimeInterval = 8
}
