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

struct MonitorPass: Sendable {
    let shadow: MonitorShadow
    let processes: [ProcessRow]?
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

@MainActor
final class Monitor {
    static let shared = Monitor()

    let cpu = CPUStore()
    let gpu = GPUStore()
    let memory = MemoryStore()
    let disk = DiskStore()
    let network = NetworkStore()
    let sensors = SensorsStore()
    let battery = BatteryStore()

    private let sampler = MonitorSampler()
    private var timer: Timer?
    private var busy = false
    private var applyToken = 0
    private var extrasBusy = false
    private var cancellables = Set<AnyCancellable>()
    private var lastPing = Date.distantPast
    private var lastSlowAlertCheck = Date.distantPast
    private var lastTop = Date.distantPast
    private var lastDropdownSample = Date.distantPast
    private var reliefWork: Task<Void, Never>?

    private(set) var viewers = MonitorViewers()
    var dropdownOpen: Bool { viewers.isOpen }
    var sampleEverything = false
    var onSample: (() -> Void)?

    func start() {
        guard cancellables.isEmpty else { return }
        AppSettings.shared.$config
            .map(\.interval)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] interval in Task { @MainActor in self?.schedule(interval) } }
            .store(in: &cancellables)
        DashboardState.shared.$expanded
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                    self?.tickExtras()
                }
            }
            .store(in: &cancellables)
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cancellables.removeAll()
        viewers = MonitorViewers()
        applyToken += 1
        busy = false
    }

    private func schedule(_ interval: Double) {
        timer?.invalidate()
        let i = SamplerTiming.interval(interval, launcherViewing: viewers.launcherOpen)
        let t = Timer(timeInterval: i, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        t.tolerance = SamplerTiming.tolerance(i)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func setDropdownOpen(_ open: Bool) {
        updateViewers { $0.dashboardOpen = open }
    }

    func setLauncherViewing(_ open: Bool) {
        updateViewers {
            $0.launcherOpen = open
            if !open { $0.launcherFocus = nil }
        }
    }

    func setLauncherFocus(_ kind: ModuleKind?) {
        updateViewers { $0.launcherFocus = kind }
    }

    private func updateViewers(_ change: (inout MonitorViewers) -> Void) {
        let before = viewers
        var after = before
        change(&after)
        guard after != before else { return }
        viewers = after
        if after.launcherOpen != before.launcherOpen { schedule(AppSettings.shared.config.interval) }
        guard after.isOpen else { return }
        guard !before.isOpen else {
            tick()
            tickExtras()
            return
        }
        applyToken += 1
        let token = applyToken
        busy = false
        Task {
            let copy = await sampler.snapshot()
            guard token == applyToken else { return }
            apply(copy, procs: nil, evaluateAlerts: false, refreshNetwork: false)
            if Date().timeIntervalSince(lastDropdownSample) >= SamplerTiming.reopenFreshness { tick() }
            tickExtras()
        }
    }

    func releaseDropdownData() {
        guard !dropdownOpen else { return }
        cpu.processes = []
        memory.processes = []
        network.processes = []
        reliefWork?.cancel()
        reliefWork = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    func isShowing(_ kind: ModuleKind) -> Bool {
        dropdownOpen && AppSettings.shared.config.enabledModules.contains(kind)
    }

    func isExpanded(_ kind: ModuleKind) -> Bool {
        isShowing(kind) && viewers.expanded(dashboard: DashboardState.shared.expanded).contains(kind)
    }

    func invalidateVolumes() {
        Task {
            await sampler.invalidateVolumes()
            tick()
        }
    }

    private func makePlan() -> SamplePlan {
        if sampleEverything {
            return makeSamplePlan(SampleContext(sampleEverything: true, hasBattery: BatteryReader.hasBattery))
        }
        let slowDue = Date().timeIntervalSince(lastSlowAlertCheck) >= 30
        if slowDue { lastSlowAlertCheck = Date() }
        let cfg = AppSettings.shared.config
        return makeSamplePlan(SampleContext(
            labelVisible: MenuBarRenderer.shared.isLabelVisible,
            metrics: cfg.menuBar.metrics,
            alerts: cfg.alerts,
            dropdownOpen: dropdownOpen,
            enabled: Set(cfg.enabledModules),
            expanded: viewers.expanded(dashboard: DashboardState.shared.expanded),
            slowDue: slowDue,
            hasBattery: BatteryReader.hasBattery
        ))
    }

    func labelBecameVisible() { tick() }

    private func tick() {
        guard !busy else { return }
        let plan = makePlan()
        guard plan.needsSample else { return }
        busy = true
        let config = AppSettings.shared.config
        let dropdown = dropdownOpen || sampleEverything
        if dropdown { lastDropdownSample = Date() }
        let token = applyToken
        Task {
            let pass = await sampler.sample(plan: plan, config: config, dropdown: dropdown)
            guard token == applyToken else { return }
            busy = false
            if let pass {
                apply(pass.shadow, procs: pass.processes, evaluateAlerts: true, refreshNetwork: plan.network)
            }
        }
    }

    private func apply(_ s: MonitorShadow, procs: [ProcessRow]?, evaluateAlerts: Bool, refreshNetwork: Bool) {
        cpu.sample = s.cpu
        cpu.user = s.cpuUser
        cpu.system = s.cpuSystem
        cpu.total = s.cpuTotal
        memory.sample = s.memory
        memory.usage = s.memUsage
        memory.pressure = s.memPressure
        if let procs {
            if isExpanded(.cpu) || sampleEverything { cpu.processes = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(8)) }
            if isExpanded(.memory) || sampleEverything { memory.processes = Array(procs.sorted { $0.memory > $1.memory }.prefix(8)) }
        }
        gpu.sample = s.gpu
        gpu.history = s.gpuHistory
        disk.sample = s.disk
        disk.read = s.diskRead
        disk.write = s.diskWrite
        network.sample = s.network
        network.download = s.netDown
        network.upload = s.netUp
        network.sessionIn = s.sessionIn
        network.sessionOut = s.sessionOut
        if refreshNetwork && dropdownOpen { network.refreshPublicIP() }
        sensors.sample = s.sensors
        sensors.cpuHistory = s.sensorCPU
        sensors.gpuHistory = s.sensorGPU
        battery.sample = s.battery
        battery.history = s.batteryHistory
        MenuBarRenderer.shared.refresh()
        tickExtras()
        if evaluateAlerts { onSample?() }
    }

    private func tickExtras() {
        guard isExpanded(.network), !extrasBusy else { return }
        let host = AppSettings.shared.config.network.pingHost
        let now = Date()
        let doPing = now.timeIntervalSince(lastPing) > SamplerTiming.pingInterval
        let doTop = now.timeIntervalSince(lastTop) > SamplerTiming.nettopInterval
        guard doPing || doTop else { return }
        extrasBusy = true
        if doPing { lastPing = now }
        if doTop { lastTop = now }
        Task {
            let result = await sampler.extras(host: host, ping: doPing, top: doTop)
            if doTop && isExpanded(.network) { network.processes = Array(result.processes.prefix(8)) }
            if doPing {
                network.latency = result.latency
                if let latency = result.latency { network.latencyHistory.append(latency) }
            }
            extrasBusy = false
        }
    }

    func launcherSample(_ update: @escaping @MainActor (LauncherSample) -> Void) {
        Task {
            let (sample, stale) = await sampler.launcherReading()
            guard stale.cpu || stale.disk || stale.network else {
                update(sample)
                return
            }
            var first = sample
            first.isComplete = false
            if stale.cpu { first.cpu = nil }
            if stale.disk, var d = first.disk { d.readRate = 0; d.writeRate = 0; first.disk = d; first.diskRatesPending = true }
            if stale.network, var n = first.network { n.inRate = 0; n.outRate = 0; first.network = n; first.networkRatesPending = true }
            update(first)
            try? await Task.sleep(for: .milliseconds(400))
            update(await sampler.launcherRates(sample, stale: stale))
        }
    }
}

struct LauncherSample: Sendable {
    var takenAt: Date
    var cpu: CPUSample?
    var memory: MemorySample?
    var gpu: GPUSample?
    var disk: DiskSample?
    var network: NetworkSample?
    var sensors: SensorsSample?
    var battery: BatterySample?
    var diskRatesPending = false
    var networkRatesPending = false
    var isComplete = true
}
