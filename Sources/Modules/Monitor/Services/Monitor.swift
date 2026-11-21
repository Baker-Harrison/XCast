import Foundation
import Darwin
import Combine
import XCastKit

struct MonitorPass: Sendable {
    let shadow: MonitorShadow
    let processes: [ProcessRow]?
}

@MainActor
final class Monitor {
    private unowned let services: MonitorServices
    let cpu = CPUStore()
    let gpu = GPUStore()
    let memory = MemoryStore()
    let disk = DiskStore()
    let network: NetworkStore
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
    var sampleEverything = false { didSet { if sampleEverything { resumeIfSuspended() } } }
    var onSample: (() -> Void)?

    init(services: MonitorServices) {
        self.services = services
        network = NetworkStore(settings: services.settings)
    }

    func start() {
        guard cancellables.isEmpty else { return }
        services.settings.$value
            .map(\.interval)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] interval in Task { @MainActor in self?.schedule(interval) } }
            .store(in: &cancellables)
        services.dashboard.expandedChanges
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                    self?.tickExtras()
                }
            }
            .store(in: &cancellables)
        services.settings.$value
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in self?.resumeIfSuspended() } }
            .store(in: &cancellables)
        tick()
    }

    private func resumeIfSuspended() {
        guard !cancellables.isEmpty, timer == nil else { return }
        schedule(services.config.interval)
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
        resumeIfSuspended()
        if after.launcherOpen != before.launcherOpen { schedule(services.config.interval) }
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
        dropdownOpen && services.config.enabledModules.contains(kind)
    }

    func isExpanded(_ kind: ModuleKind) -> Bool {
        isShowing(kind) && viewers.expanded(dashboard: services.dashboard.expanded).contains(kind)
    }

    func topProcesses() async -> [ProcessRow] { await sampler.processes() }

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
        let cfg = services.config
        return makeSamplePlan(SampleContext(
            labelVisible: services.renderer.isLabelVisible,
            metrics: cfg.menuBar.metrics,
            alerts: cfg.alerts,
            dropdownOpen: dropdownOpen,
            enabled: Set(cfg.enabledModules),
            expanded: viewers.expanded(dashboard: services.dashboard.expanded),
            slowDue: slowDue,
            hasBattery: BatteryReader.hasBattery
        ))
    }

    func labelBecameVisible() {
        resumeIfSuspended()
        tick()
    }

    private func tick() {
        guard !busy else { return }
        Signpost.measure("monitorTick") { startPass() }
    }

    private func startPass() {
        let plan = makePlan()
        guard plan.needsSample else {
            timer?.invalidate()
            timer = nil
            return
        }
        busy = true
        let config = services.config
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

    static func update<Store: AnyObject, Value: Equatable>(_ store: Store, _ path: ReferenceWritableKeyPath<Store, Value>, _ new: Value) {
        if store[keyPath: path] != new { store[keyPath: path] = new }
    }

    private func apply(_ s: MonitorShadow, procs: [ProcessRow]?, evaluateAlerts: Bool, refreshNetwork: Bool) {
        Self.update(cpu, \.sample, s.cpu)
        Self.update(cpu, \.user, s.cpuUser)
        Self.update(cpu, \.system, s.cpuSystem)
        Self.update(cpu, \.total, s.cpuTotal)
        Self.update(memory, \.sample, s.memory)
        Self.update(memory, \.usage, s.memUsage)
        Self.update(memory, \.pressure, s.memPressure)
        if let procs {
            if isExpanded(.cpu) || sampleEverything { cpu.processes = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(8)) }
            if isExpanded(.memory) || sampleEverything { memory.processes = Array(procs.sorted { $0.memory > $1.memory }.prefix(8)) }
        }
        Self.update(gpu, \.sample, s.gpu)
        Self.update(gpu, \.history, s.gpuHistory)
        Self.update(disk, \.sample, s.disk)
        Self.update(disk, \.read, s.diskRead)
        Self.update(disk, \.write, s.diskWrite)
        Self.update(network, \.sample, s.network)
        Self.update(network, \.download, s.netDown)
        Self.update(network, \.upload, s.netUp)
        Self.update(network, \.sessionIn, s.sessionIn)
        Self.update(network, \.sessionOut, s.sessionOut)
        if refreshNetwork && dropdownOpen { network.refreshPublicIP() }
        Self.update(sensors, \.sample, s.sensors)
        Self.update(sensors, \.cpuHistory, s.sensorCPU)
        Self.update(sensors, \.gpuHistory, s.sensorGPU)
        Self.update(battery, \.sample, s.battery)
        Self.update(battery, \.history, s.batteryHistory)
        services.renderer.refresh()
        tickExtras()
        if evaluateAlerts { onSample?() }
    }

    private func tickExtras() {
        guard isExpanded(.network), !extrasBusy else { return }
        let host = services.config.network.pingHost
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
