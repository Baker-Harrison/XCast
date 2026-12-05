import Foundation

struct MonitorShadow: Sendable {
    var cpu = CPUSample()
    var cpuUser = History()
    var cpuSystem = History()
    var cpuTotal = History()
    var memory = MemorySample()
    var gpu = GPUSample()
    var gpuHistory = History()
    var disk = DiskSample()
    var network = NetworkSample()
    var netDown = History()
    var netUp = History()
    var sensors = SensorsSample()
    var sensorCPU = History()
    var sensorGPU = History()
    var battery = BatterySample()
    var signature: [MenuBarRenderer.Cell] = []

    var readings: MenuBarRenderer.Readings {
        MenuBarRenderer.Readings(cpu: cpu, memory: memory, gpu: gpu, disk: disk, network: network, sensors: sensors, battery: battery)
    }
}

actor MonitorSampler {
    private let cpuReader = CPUReader()
    private lazy var gpuReader = GPUReader()
    private lazy var memoryReader = MemoryReader()
    private lazy var diskReader = DiskReader()
    private lazy var networkReader = NetworkReader()
    private lazy var sensorsReader = SensorsReader()
    private lazy var batteryReader = BatteryReader()
    private lazy var processReader = ProcessReader()
    private var shadow = MonitorShadow()
    private var lastCPURead = Date.distantPast
    private var lastDiskRead = Date.distantPast
    private var lastNetworkRead = Date.distantPast

    func snapshot() -> MonitorShadow { shadow }

    func processes() async -> [ProcessRow] { await processReader.sample() }

    func invalidateVolumes() { diskReader.invalidateVolumes() }

    func sample(plan: SamplePlan, config: Config, dropdown: Bool) async -> MonitorPass? {
        let now = Date()
        if plan.cpu { lastCPURead = now }
        if plan.disk { lastDiskRead = now }
        if plan.network { lastNetworkRead = now }
        let cpu = plan.cpu ? cpuReader.read() : nil
        let mem = plan.memory ? memoryReader.read() : nil
        let gpu = plan.gpu ? gpuReader.read() : nil
        let disk = plan.disk ? diskReader.read() : nil
        let net = plan.network ? networkReader.read(includeDetails: plan.wifi) : nil
        let sensors = plan.sensors.map { sensorsReader.read($0) }
        let battery = plan.battery.map { batteryReader.read($0) }
        let procs = plan.processes ? await processReader.sample() : nil
        fold(cpu: cpu, mem: mem, gpu: gpu, disk: disk, net: net, sensors: sensors, battery: battery)

        let signature = MenuBarRenderer.sampleCells(config: config, readings: shadow.readings)
        let mustPublish = dropdown || signature != shadow.signature || alertsNeedPublish(plan: plan, alerts: config.alerts)
        guard mustPublish else { return nil }
        shadow.signature = signature
        return MonitorPass(shadow: shadow, plan: plan, processes: procs)
    }

    private func fold(cpu c: CPUSample?, mem: MemorySample?, gpu g: GPUSample?, disk d: DiskSample?,
                      net n: NetworkSample?, sensors s: SensorsSample?, battery b: BatterySample?) {
        if let c {
            shadow.cpu = c
            shadow.cpuUser.append(c.user + c.nice)
            shadow.cpuSystem.append(c.system)
            shadow.cpuTotal.append(c.total)
        }
        if let mem { shadow.memory = mem }
        if let g {
            shadow.gpu = g
            shadow.gpuHistory.append(g.utilization)
        }
        if let d { shadow.disk = d }
        if let n {
            shadow.network = n
            shadow.netDown.append(n.inRate)
            shadow.netUp.append(n.outRate)
        }
        if let s {
            shadow.sensors = s
            if let t = s.cpu { shadow.sensorCPU.append(t) }
            if let t = s.gpu { shadow.sensorGPU.append(t) }
        }
        if let b { shadow.battery = b }
    }

    func launcherReading() -> (sample: LauncherSample, stale: (cpu: Bool, disk: Bool, network: Bool)) {
        let now = Date()
        let stale = (cpu: now.timeIntervalSince(lastCPURead) > 5,
                     disk: now.timeIntervalSince(lastDiskRead) > 5,
                     network: now.timeIntervalSince(lastNetworkRead) > 5)
        var sample = LauncherSample(takenAt: now)
        sample.memory = memoryReader.read()
        sample.gpu = gpuReader.read()
        sample.sensors = sensorsReader.read(.summary)
        if BatteryReader.hasBattery { sample.battery = batteryReader.read(.basic) }
        sample.cpu = cpuReader.read()
        sample.disk = diskReader.read()
        sample.network = networkReader.read(includeDetails: true)
        lastCPURead = now
        lastDiskRead = now
        lastNetworkRead = now
        return (sample, stale)
    }

    func launcherRates(_ base: LauncherSample, stale: (cpu: Bool, disk: Bool, network: Bool)) -> LauncherSample {
        var sample = base
        let now = Date()
        if stale.cpu { sample.cpu = cpuReader.read(); lastCPURead = now }
        if stale.disk { sample.disk = diskReader.read(); lastDiskRead = now }
        if stale.network { sample.network = networkReader.read(includeDetails: true); lastNetworkRead = now }
        sample.takenAt = now
        return sample
    }
}
