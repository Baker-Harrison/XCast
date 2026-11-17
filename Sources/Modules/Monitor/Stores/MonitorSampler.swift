import Foundation
import Darwin
import Combine

struct MonitorShadow: Sendable {
    var cpu = CPUSample()
    var cpuUser = History()
    var cpuSystem = History()
    var cpuTotal = History()
    var memory = MemorySample()
    var memUsage = History()
    var memPressure = History()
    var gpu = GPUSample()
    var gpuHistory = History()
    var disk = DiskSample()
    var diskRead = History()
    var diskWrite = History()
    var network = NetworkSample()
    var netDown = History()
    var netUp = History()
    var sessionIn: UInt64 = 0
    var sessionOut: UInt64 = 0
    var sessionBaseline: (UInt64, UInt64)?
    var sensors = SensorsSample()
    var sensorCPU = History()
    var sensorGPU = History()
    var battery = BatterySample()
    var batteryHistory = History(capacity: 180)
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

    func processes() -> [ProcessRow] { processReader.sample() }

    func invalidateVolumes() { diskReader.invalidateVolumes() }

    func sample(plan: SamplePlan, config: Config, dropdown: Bool) -> MonitorPass? {
        let now = Date()
        if plan.cpu { lastCPURead = now }
        if plan.disk { lastDiskRead = now }
        if plan.network { lastNetworkRead = now }
        let cpu = plan.cpu ? cpuReader.read() : nil
        let mem = plan.memory ? memoryReader.read() : nil
        let gpu = plan.gpu ? gpuReader.read() : nil
        let disk = plan.disk ? diskReader.read() : nil
        let net = plan.network ? networkReader.read(includeWiFi: plan.wifi) : nil
        let sensors = plan.sensors.map { sensorsReader.read($0) }
        let battery = plan.battery.map { batteryReader.read($0) }
        let procs = plan.processes ? processReader.sample() : nil
        fold(cpu: cpu, mem: mem, gpu: gpu, disk: disk, net: net, sensors: sensors, battery: battery)

        let signature = MenuBarRenderer.sampleCells(config: config, readings: shadow.readings)
        let mustPublish = dropdown || signature != shadow.signature || alertsNeedPublish(plan: plan, alerts: config.alerts)
        guard mustPublish else { return nil }
        shadow.signature = signature
        return MonitorPass(shadow: shadow, processes: procs)
    }

    private func fold(cpu c: CPUSample?, mem: MemorySample?, gpu g: GPUSample?, disk d: DiskSample?,
                      net n: NetworkSample?, sensors s: SensorsSample?, battery b: BatterySample?) {
        if let c {
            shadow.cpu = c
            shadow.cpuUser.append(c.user + c.nice)
            shadow.cpuSystem.append(c.system)
            shadow.cpuTotal.append(c.total)
        }
        if let mem {
            shadow.memory = mem
            shadow.memUsage.append(mem.usage)
            shadow.memPressure.append(mem.pressure)
        }
        if let g {
            shadow.gpu = g
            shadow.gpuHistory.append(g.utilization)
        }
        if let d {
            shadow.disk = d
            shadow.diskRead.append(d.readRate)
            shadow.diskWrite.append(d.writeRate)
        }
        if let n {
            shadow.network = n
            shadow.netDown.append(n.inRate)
            shadow.netUp.append(n.outRate)
            let totIn = n.interfaces.reduce(0) { $0 + $1.totalIn }
            let totOut = n.interfaces.reduce(0) { $0 + $1.totalOut }
            if let base = shadow.sessionBaseline, totIn >= base.0, totOut >= base.1 {
                shadow.sessionIn = totIn - base.0
                shadow.sessionOut = totOut - base.1
            } else {
                shadow.sessionBaseline = (totIn, totOut)
            }
        }
        if let s {
            shadow.sensors = s
            if let t = s.cpu { shadow.sensorCPU.append(t) }
            if let t = s.gpu { shadow.sensorGPU.append(t) }
        }
        if let b {
            shadow.battery = b
            shadow.batteryHistory.append(b.percent)
        }
    }

    func extras(host: String, ping: Bool, top: Bool) -> (processes: [NetProcessRow], latency: Double?) {
        (top ? networkReader.topProcesses() : [], ping ? networkReader.ping(host) : nil)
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
        let cpu = cpuReader.read()
        let disk = diskReader.read()
        let network = networkReader.read(includeWiFi: true)
        lastCPURead = now
        lastDiskRead = now
        lastNetworkRead = now
        sample.cpu = cpu
        sample.disk = disk
        sample.network = network
        return (sample, stale)
    }

    func launcherRates(_ base: LauncherSample, stale: (cpu: Bool, disk: Bool, network: Bool)) -> LauncherSample {
        var sample = base
        let now = Date()
        if stale.cpu { sample.cpu = cpuReader.read(); lastCPURead = now }
        if stale.disk { sample.disk = diskReader.read(); lastDiskRead = now }
        if stale.network { sample.network = networkReader.read(includeWiFi: true); lastNetworkRead = now }
        sample.takenAt = now
        return sample
    }
}
