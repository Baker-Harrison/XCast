import Foundation
import Darwin
import Combine

/// Owns every reader, drives the sampling timer and publishes results to the stores.
///
/// Energy model: with the dropdown closed only the menu bar metrics (and any enabled alerts)
/// are sampled. Everything else is read only while its page is visible.
final class Monitor {
    static let shared = Monitor()

    let cpu = CPUStore()
    let gpu = GPUStore()
    let memory = MemoryStore()
    let disk = DiskStore()
    let network = NetworkStore()
    let sensors = SensorsStore()
    let battery = BatteryStore()

    private let queue = DispatchQueue(label: "app.xcast.monitor.sampler", qos: .utility)
    private let extrasQueue = DispatchQueue(label: "app.xcast.monitor.extras", qos: .utility)
    private lazy var gpuReader = GPUReader()
    private lazy var memoryReader = MemoryReader()
    private lazy var diskReader = DiskReader()
    private lazy var networkReader = NetworkReader()
    private lazy var sensorsReader = SensorsReader()
    private lazy var batteryReader = BatteryReader()
    private lazy var processReader = ProcessReader()

    private var timer: Timer?
    private let stateLock = NSLock()
    private var busy = false
    private var applyToken = 0
    private var extrasBusy = false
    private var cancellables = Set<AnyCancellable>()
    private var lastPing = Date.distantPast
    private var lastSlowAlertCheck = Date.distantPast
    private var lastTop = Date.distantPast
    /// When the last sampling pass for an open dropdown started.
    private var lastDropdownSample = Date.distantPast
    private var reliefWork: DispatchWorkItem?

    /// Latest samples and histories. Touched on the sampler queue, copied to the stores
    /// on the main thread only when the menu bar, the dropdown, or an alert needs it.
    private struct Shadow {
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
    private var shadow = Shadow()

    /// True while the dropdown is on screen (driven by NSPopover delegate callbacks).
    private(set) var dropdownOpen = false

    /// Debug: sample every module at full detail regardless of visibility (snapshot mode).
    var sampleEverything = false

    /// Called after each publish (used by alerts).
    var onSample: (() -> Void)?

    func start() {
        guard cancellables.isEmpty else { return }
        AppSettings.shared.$config
            .map(\.interval)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] interval in self?.schedule(interval) }
            .store(in: &cancellables)
        DashboardState.shared.$expanded
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                // Let the @Published value land before planning.
                DispatchQueue.main.async { self?.tick(); self?.tickExtras() }
            }
            .store(in: &cancellables)
        tick()
    }

    /// Stops sampling and drops any publish still in flight. `start()` picks up again.
    func stop() {
        timer?.invalidate()
        timer = nil
        cancellables.removeAll()
        dropdownOpen = false
        // Waits for a pass already on the sampler queue; its publish then sees a stale token.
        queue.sync { _ = self.bumpToken() }
        setBusy(false)
    }

    private func schedule(_ interval: Double) {
        timer?.invalidate()
        let i = SamplerTiming.interval(interval)
        let t = Timer(timeInterval: i, repeats: true) { [weak self] _ in self?.tick() }
        // Generous tolerance lets macOS coalesce our wakeups with other timers.
        t.tolerance = SamplerTiming.tolerance(i)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Visibility

    func setDropdownOpen(_ open: Bool) {
        guard open != dropdownOpen else { return }
        dropdownOpen = open
        if open {
            // Samples taken while the dropdown was closed live in `shadow`. Copy them
            // onto the stores before the view reads, and invalidate any publish that
            // was already queued for the closed dropdown.
            var copy = Shadow()
            queue.sync {
                _ = self.bumpToken()
                copy = self.shadow
            }
            apply(copy, procs: nil, evaluateAlerts: false, refreshNetwork: false)
            setBusy(false)
            // Reopening right after a close already has fresh dropdown data on screen; let the
            // regular timer refresh it instead of forcing another full pass (and `ps` spawn).
            if Date().timeIntervalSince(lastDropdownSample) >= SamplerTiming.reopenFreshness {
                tick()
            }
            tickExtras()
        }
    }

    /// Called once the closed dropdown's view tree has been released: drop data that is only
    /// meaningful while visible and give the freed memory back to the OS.
    func releaseDropdownData() {
        guard !dropdownOpen else { return }
        cpu.processes = []
        memory.processes = []
        network.processes = []
        reliefWork?.cancel()
        let work = DispatchWorkItem { malloc_zone_pressure_relief(nil, 0) }
        reliefWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Whether a module's section is on screen (dropdown open and section enabled).
    func isShowing(_ kind: ModuleKind) -> Bool {
        dropdownOpen && AppSettings.shared.config.enabledModules.contains(kind)
    }

    /// Whether a module's section is on screen with its details expanded.
    func isExpanded(_ kind: ModuleKind) -> Bool {
        isShowing(kind) && DashboardState.shared.expanded.contains(kind)
    }

    func invalidateVolumes() {
        queue.async { self.diskReader.invalidateVolumes() }
        tick()
    }

    // MARK: Planning

    private func makePlan() -> SamplePlan {
        // Snapshot mode reads everything and does not advance the slow-alert clock.
        if sampleEverything {
            return makeSamplePlan(SampleContext(sampleEverything: true, hasBattery: BatteryReader.hasBattery))
        }
        // Slow-moving alert inputs (disk space, battery level) only need a look every 30s.
        let slowDue = Date().timeIntervalSince(lastSlowAlertCheck) >= 30
        if slowDue { lastSlowAlertCheck = Date() }
        let cfg = AppSettings.shared.config
        return makeSamplePlan(SampleContext(
            labelVisible: MenuBarRenderer.shared.isLabelVisible,
            metrics: cfg.menuBar.metrics,
            alerts: cfg.alerts,
            dropdownOpen: dropdownOpen,
            enabled: Set(cfg.enabledModules),
            expanded: DashboardState.shared.expanded,
            slowDue: slowDue,
            hasBattery: BatteryReader.hasBattery
        ))
    }

    // MARK: Sampling

    /// Catch up immediately when the label reappears, rather than waiting for the next tick.
    func labelBecameVisible() { tick() }

    private func tick() {
        guard !isBusy() else { return }
        let plan = makePlan()
        // Nothing visible and no alert needs data right now: skip the whole pass.
        guard plan.needsSample else { return }
        setBusy(true)
        let config = AppSettings.shared.config
        // Snapshot mode has no dropdown, but the rendered panels read the stores directly.
        let dropdown = dropdownOpen || sampleEverything
        if dropdown { lastDropdownSample = Date() }
        queue.async { [self] in
            let now = Date()
            if plan.cpu { lastCPURead = now }
            if plan.disk { lastDiskRead = now }
            if plan.network { lastNetworkRead = now }
            let cpu = plan.cpu ? self.cpu.reader.read() : nil
            let mem = plan.memory ? memoryReader.read() : nil
            let gpu = plan.gpu ? gpuReader.read() : nil
            let disk = plan.disk ? diskReader.read() : nil
            let net = plan.network ? networkReader.read(includeWiFi: plan.wifi) : nil
            let sensors = plan.sensors.map { sensorsReader.read($0) }
            let battery = plan.battery.map { batteryReader.read($0) }
            let procs = plan.processes ? processReader.sample() : nil
            fold(cpu: cpu, mem: mem, gpu: gpu, disk: disk, net: net, sensors: sensors, battery: battery,
                 procs: procs, config: config, plan: plan, dropdown: dropdown)
        }
    }

    /// Records the sample on the sampler queue. Wakes the main thread only when the menu bar
    /// text would change, the dropdown is open, or an enabled alert needs the new values.
    private func fold(cpu c: CPUSample?, mem: MemorySample?, gpu g: GPUSample?, disk d: DiskSample?,
                      net n: NetworkSample?, sensors s: SensorsSample?, battery b: BatterySample?,
                      procs: [ProcessRow]?, config: Config, plan: SamplePlan, dropdown: Bool) {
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

        let signature = MenuBarRenderer.sampleCells(config: config, readings: shadow.readings)
        let mustPublish = dropdown || signature != shadow.signature || alertsNeedPublish(plan: plan, alerts: config.alerts)
        if mustPublish {
            shadow.signature = signature
            let copy = shadow
            let token = currentToken()
            DispatchQueue.main.async { [self] in
                // setDropdownOpen bumps the token after copying this shadow itself.
                guard token == currentToken() else { return }
                apply(copy, procs: procs, evaluateAlerts: true, refreshNetwork: plan.network)
                setBusy(false)
            }
        } else {
            setBusy(false)
        }
    }

    private func apply(_ s: Shadow, procs: [ProcessRow]?, evaluateAlerts: Bool, refreshNetwork: Bool) {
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

    private func isBusy() -> Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return busy
    }

    private func setBusy(_ value: Bool) {
        stateLock.lock(); busy = value; stateLock.unlock()
    }

    private func currentToken() -> Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return applyToken
    }

    private func bumpToken() -> Int {
        stateLock.lock(); applyToken += 1; let token = applyToken; stateLock.unlock()
        return token
    }

    /// Slow, process-spawning extras, only while the Network row is expanded:
    /// ping every 5 s and per-app bandwidth (nettop, which itself takes ~1 s) every 4 s.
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
        extrasQueue.async { [self] in
            let procs = doTop ? networkReader.topProcesses() : []
            let latency = doPing ? networkReader.ping(host) : nil
            DispatchQueue.main.async { [self] in
                if doTop && isExpanded(.network) { network.processes = Array(procs.prefix(8)) }
                if doPing {
                    network.latency = latency
                    if let latency { network.latencyHistory.append(latency) }
                }
                extrasBusy = false
            }
        }
    }

    // MARK: Launcher

    /// When the rate readers (CPU ticks, disk and network counters) last ran. Sampler queue only.
    private var lastCPURead = Date.distantPast
    private var lastDiskRead = Date.distantPast
    private var lastNetworkRead = Date.distantPast

    /// One reading of what the launcher's metric cards show, taken on the sampler queue
    /// (the SMC is not thread-safe). Nothing is scheduled: this runs once per request.
    /// Rates need two readings; when the timer hasn't read them recently, they are primed
    /// first and read again a moment later, so `update` may be called twice.
    func launcherSample(_ update: @escaping (LauncherSample) -> Void) {
        queue.async { [self] in
            let now = Date()
            let staleCPU = now.timeIntervalSince(lastCPURead) > 5
            let staleDisk = now.timeIntervalSince(lastDiskRead) > 5
            let staleNetwork = now.timeIntervalSince(lastNetworkRead) > 5
            var sample = LauncherSample(takenAt: now)
            sample.memory = memoryReader.read()
            sample.gpu = gpuReader.read()
            sample.sensors = sensorsReader.read(.summary)
            if BatteryReader.hasBattery { sample.battery = batteryReader.read(.basic) }
            let cpuNow = self.cpu.reader.read()
            let disk = diskReader.read()
            let network = networkReader.read(includeWiFi: true)
            lastCPURead = now
            lastDiskRead = now
            lastNetworkRead = now
            if !staleCPU { sample.cpu = cpuNow }
            if !staleDisk { sample.disk = disk }
            if !staleNetwork { sample.network = network }
            guard staleCPU || staleDisk || staleNetwork else {
                DispatchQueue.main.async { update(sample) }
                return
            }
            // Volumes and addresses don't need a delta; show them right away.
            var first = sample
            first.isComplete = false
            if staleDisk { var d = disk; d.readRate = 0; d.writeRate = 0; first.disk = d; first.diskRatesPending = true }
            if staleNetwork { var n = network; n.inRate = 0; n.outRate = 0; first.network = n; first.networkRatesPending = true }
            DispatchQueue.main.async { update(first) }
            queue.asyncAfter(deadline: .now() + 0.4) { [self] in
                let later = Date()
                if staleCPU { sample.cpu = self.cpu.reader.read(); lastCPURead = later }
                if staleDisk { sample.disk = diskReader.read(); lastDiskRead = later }
                if staleNetwork { sample.network = networkReader.read(includeWiFi: true); lastNetworkRead = later }
                sample.takenAt = later
                DispatchQueue.main.async { update(sample) }
            }
        }
    }
}

/// What the launcher's metric cards show. Missing values haven't been read yet.
struct LauncherSample {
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
    /// False for the quick first answer whose rates are still being measured.
    var isComplete = true
}
