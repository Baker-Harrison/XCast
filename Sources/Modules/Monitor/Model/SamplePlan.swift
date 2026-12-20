import Foundation

struct MonitorViewers: Equatable, Sendable {
    var dashboardOpen = false, launcherOpen = false, launcherFocus: ModuleKind?
    var isOpen: Bool { dashboardOpen || launcherOpen }
    func expanded(dashboard: Set<ModuleKind>) -> Set<ModuleKind> {
        var kinds = dashboardOpen ? dashboard : []
        if launcherOpen, let launcherFocus { kinds.insert(launcherFocus) }
        return kinds
    }
}

struct SamplePlan: Equatable, Sendable {
    var cpu = false, memory = false, gpu = false, disk = false, volumes = false, network = false, wifi = false, processes = false
    var sensors: SensorsReader.Detail? = nil, battery: BatteryReader.Detail? = nil
    var needsSample: Bool { cpu || memory || gpu || disk || network || sensors != nil || battery != nil || processes }
}

struct SampleContext: Equatable, Sendable {
    var labelVisible = true, metrics: [MenuMetric] = [], alerts = AlertsConfig(), dropdownOpen = false
    var enabled: Set<ModuleKind> = [], expanded: Set<ModuleKind> = [], slowDue = false, hasBattery = false
}

func makeSamplePlan(_ c: SampleContext) -> SamplePlan {
    let metrics = c.labelVisible ? Set(c.metrics) : [], a = c.alerts
    func showing(_ k: ModuleKind) -> Bool { c.dropdownOpen && c.enabled.contains(k) }
    func expanded(_ k: ModuleKind) -> Bool { showing(k) && c.expanded.contains(k) }
    var p = SamplePlan(
        cpu: metrics.contains(.cpu) || a.cpuEnabled || showing(.cpu),
        memory: metrics.contains(.memory) || a.memoryEnabled || showing(.memory),
        gpu: metrics.contains(.gpu) || showing(.gpu),
        disk: metrics.contains(.disk) || showing(.disk) || (a.diskEnabled && c.slowDue),
        network: metrics.contains(.network) || showing(.network), wifi: showing(.network),
        processes: expanded(.cpu) || expanded(.memory)
    )
    p.volumes = p.disk
    if expanded(.sensors) { p.sensors = .full }
    else if showing(.sensors) || expanded(.cpu) || expanded(.gpu) || expanded(.disk) || expanded(.battery)
                || !metrics.isDisjoint(with: [.cpuTemp, .gpuTemp, .fan, .power]) || a.tempEnabled { p.sensors = .summary }
    if c.hasBattery {
        if showing(.battery) || metrics.contains(.battery) { p.battery = expanded(.battery) ? .full : .basic }
        else if (a.batteryLowEnabled || a.batteryFullEnabled) && c.slowDue { p.battery = .basic }
    }
    return p
}

func alertsNeedPublish(plan: SamplePlan, alerts: AlertsConfig) -> Bool {
    (alerts.cpuEnabled && plan.cpu) || (alerts.memoryEnabled && plan.memory) || (alerts.tempEnabled && plan.sensors != nil)
        || ((alerts.batteryLowEnabled || alerts.batteryFullEnabled) && plan.battery != nil) || (alerts.diskEnabled && plan.disk)
}

enum SamplerTiming: Sendable {
    static let launcherInterval: TimeInterval = 1, reopenFreshness: TimeInterval = 1, pingInterval: TimeInterval = 10, nettopInterval: TimeInterval = 8
    static func interval(_ requested: Double) -> Double { max(0.5, requested) }
    static func interval(_ requested: Double, launcherViewing: Bool) -> Double { launcherViewing ? min(interval(requested), launcherInterval) : interval(requested) }
    static func tolerance(_ interval: Double) -> Double { interval * 0.25 }
}
