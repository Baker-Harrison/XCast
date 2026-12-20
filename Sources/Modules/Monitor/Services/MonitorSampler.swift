import Foundation

struct MonitorShadow: Equatable, Sendable {
    var cpu = CPUSample(), cpuUser = History(), cpuSystem = History(), cpuTotal = History()
    var memory = MemorySample(), gpu = GPUSample(), gpuHistory = History(), disk = DiskSample()
    var network = NetworkSample(), netDown = History(), netUp = History()
    var sensors = SensorsSample(), sensorCPU = History(), sensorGPU = History(), battery = BatterySample()
    var signature: [MenuBarRenderer.Cell] = []
}

struct MonitorPass: Sendable { let shadow: MonitorShadow; let plan: SamplePlan; let processes: [ProcessRow]? }

actor MonitorSampler {
    private let cpuReader = CPUReader()
    private lazy var gpuReader = GPUReader()
    private lazy var memoryReader = MemoryReader()
    private lazy var diskReader = DiskReader()
    private lazy var networkReader = NetworkReader()
    private lazy var sensorsReader = SensorsReader()
    private lazy var batteryReader = BatteryReader()
    private lazy var processReader = ProcessReader()
    private var shadow = MonitorShadow(), lastCPURead = Date.distantPast, lastDiskRead = Date.distantPast, lastNetworkRead = Date.distantPast

    func snapshot() -> MonitorShadow { shadow }
    func processes() async -> [ProcessRow] { await processReader.sample() }
    func invalidateVolumes() { diskReader.invalidateVolumes() }

    func sample(plan: SamplePlan, config: Config, dropdown: Bool) async -> MonitorPass? {
        let now = Date()
        if plan.cpu { lastCPURead = now }; if plan.disk { lastDiskRead = now }; if plan.network { lastNetworkRead = now }
        let procs = plan.processes ? await processReader.sample() : nil
        fold(cpu: plan.cpu ? cpuReader.read() : nil, mem: plan.memory ? memoryReader.read() : nil, gpu: plan.gpu ? gpuReader.read() : nil,
             disk: plan.disk ? diskReader.read() : nil, net: plan.network ? networkReader.read(includeDetails: plan.wifi) : nil,
             sensors: plan.sensors.map { sensorsReader.read($0) }, battery: plan.battery.map { batteryReader.read($0) })
        let signature = MenuBarRenderer.sampleCells(config: config, shadow: shadow)
        guard dropdown || signature != shadow.signature || alertsNeedPublish(plan: plan, alerts: config.alerts) else { return nil }
        shadow.signature = signature
        return MonitorPass(shadow: shadow, plan: plan, processes: procs)
    }

    private func fold(cpu c: CPUSample? = nil, mem: MemorySample? = nil, gpu g: GPUSample? = nil, disk d: DiskSample? = nil,
                      net n: NetworkSample? = nil, sensors s: SensorsSample? = nil, battery b: BatterySample? = nil) {
        if let c { shadow.cpu = c; shadow.cpuUser.append(c.user + c.nice); shadow.cpuSystem.append(c.system); shadow.cpuTotal.append(c.total) }
        if let mem { shadow.memory = mem }
        if let g { shadow.gpu = g; shadow.gpuHistory.append(g.utilization) }
        if let d { shadow.disk = d }
        if let n { shadow.network = n; shadow.netDown.append(n.inRate); shadow.netUp.append(n.outRate) }
        if let s { shadow.sensors = s; if let t = s.cpu { shadow.sensorCPU.append(t) }; if let t = s.gpu { shadow.sensorGPU.append(t) } }
        if let b { shadow.battery = b }
    }

    func launcherReading() -> (shadow: MonitorShadow, stale: (cpu: Bool, disk: Bool, network: Bool)) {
        let now = Date()
        let stale = (now.timeIntervalSince(lastCPURead) > 5, now.timeIntervalSince(lastDiskRead) > 5, now.timeIntervalSince(lastNetworkRead) > 5)
        fold(cpu: cpuReader.read(), mem: memoryReader.read(), gpu: gpuReader.read(), disk: diskReader.read(),
             net: networkReader.read(includeDetails: true), sensors: sensorsReader.read(.summary),
             battery: BatteryReader.hasBattery ? batteryReader.read(.basic) : nil)
        lastCPURead = now; lastDiskRead = now; lastNetworkRead = now
        return (shadow, stale)
    }

    func launcherRates(stale: (cpu: Bool, disk: Bool, network: Bool)) -> MonitorShadow {
        let now = Date()
        fold(cpu: stale.cpu ? cpuReader.read() : nil, disk: stale.disk ? diskReader.read() : nil, net: stale.network ? networkReader.read(includeDetails: true) : nil)
        if stale.cpu { lastCPURead = now }; if stale.disk { lastDiskRead = now }; if stale.network { lastNetworkRead = now }
        return shadow
    }
}
