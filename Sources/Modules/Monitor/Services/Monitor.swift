import Foundation
import Darwin
import Combine
import XCastKit

struct MonitorPass: Sendable { let shadow: MonitorShadow; let plan: SamplePlan; let processes: [ProcessRow]? }

struct LauncherSample: Sendable {
    var takenAt: Date
    var cpu: CPUSample?, memory: MemorySample?, gpu: GPUSample?, disk: DiskSample?
    var network: NetworkSample?, sensors: SensorsSample?, battery: BatterySample?
    var diskRatesPending = false, networkRatesPending = false, isComplete = true
}

@MainActor
final class Monitor {
    private unowned let services: MonitorServices
    let cpu = CPUStore(), gpu = GPUStore(), memory = MemoryStore(), disk = DiskStore()
    let network: NetworkStore
    let sensors = SensorsStore(), battery = BatteryStore()

    private let sampler = MonitorSampler()
    private var timer: Timer?, reliefWork: Task<Void, Never>?
    private var busy = false, extrasBusy = false, launcherInFlight = false, fetchingProcesses = false
    private var applyToken = 0
    private var cancellables = Set<AnyCancellable>()
    private var lastPing = Date.distantPast, lastSlowAlertCheck = Date.distantPast, lastTop = Date.distantPast
    private var lastDropdownSample = Date.distantPast, lastLauncherRequest = Date.distantPast, processesTaken = Date.distantPast
    private var launcherCache: LauncherSample?
    private var cachedProcesses: [ProcessRow] = []

    private(set) var viewers = MonitorViewers()
    var dropdownOpen: Bool { viewers.isOpen }
    var onSample: (() -> Void)?

    init(services: MonitorServices) {
        self.services = services
        network = NetworkStore(settings: services.settings)
    }

    func start() {
        guard cancellables.isEmpty else { return }
        services.settings.$value.map(\.interval).removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] interval in Task { @MainActor in self?.schedule(interval) } }
            .store(in: &cancellables)
        services.settings.$value.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in self?.resumeIfSuspended() } }
            .store(in: &cancellables)
        tick()
    }

    private func resumeIfSuspended() {
        guard !cancellables.isEmpty, timer == nil else { return }
        schedule(services.config.interval); tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        cancellables.removeAll()
        viewers = MonitorViewers(); applyToken += 1; busy = false
        releaseLauncherCache()
    }

    private func schedule(_ interval: Double) {
        timer?.invalidate()
        let i = SamplerTiming.interval(interval, launcherViewing: viewers.launcherOpen)
        timer = MainThread.repeating(every: i, tolerance: SamplerTiming.tolerance(i)) { [weak self] in self?.tick() }
    }

    private var launcherViewCount = 0

    func setLauncherViewing(_ open: Bool) {
        launcherViewCount = max(0, launcherViewCount + (open ? 1 : -1))
        let visible = launcherViewCount > 0
        updateViewers {
            $0.launcherOpen = visible
            if !visible { $0.launcherFocus = nil }
        }
    }
    func setLauncherFocus(_ kind: ModuleKind?) { updateViewers { $0.launcherFocus = kind } }

    private func updateViewers(_ change: (inout MonitorViewers) -> Void) {
        let before = viewers
        var after = before
        change(&after)
        guard after != before else { return }
        viewers = after
        resumeIfSuspended()
        if after.launcherOpen != before.launcherOpen { schedule(services.config.interval) }
        guard after.isOpen else { return }
        guard !before.isOpen else { tick(); tickExtras(); return }
        applyToken += 1; let token = applyToken; busy = false
        Task {
            let copy = await sampler.snapshot()
            guard token == applyToken else { return }
            apply(copy, plan: nil, procs: nil, evaluateAlerts: false)
            if Date().timeIntervalSince(lastDropdownSample) >= SamplerTiming.reopenFreshness { tick() }
            tickExtras()
        }
    }

    func releaseDropdownData() {
        guard !dropdownOpen else { return }
        cpu.processes = []; memory.processes = []; network.processes = []
        reliefWork?.cancel()
        reliefWork = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { malloc_zone_pressure_relief(nil, 0) }
        }
    }

    func releaseLauncherCache() { launcherCache = nil; cachedProcesses = []; processesTaken = .distantPast }

    func isExpanded(_ kind: ModuleKind) -> Bool {
        dropdownOpen && services.config.enabledModules.contains(kind) && viewers.expanded(dashboard: []).contains(kind)
    }

    func invalidateVolumes() { Task { await sampler.invalidateVolumes(); tick() } }
    func labelBecameVisible() { resumeIfSuspended(); tick() }

    private func makePlan() -> SamplePlan {
        let slowDue = Date().timeIntervalSince(lastSlowAlertCheck) >= 30
        if slowDue { lastSlowAlertCheck = Date() }
        let cfg = services.config
        return makeSamplePlan(SampleContext(
            labelVisible: services.renderer.isLabelVisible, metrics: cfg.menuBar.metrics, alerts: cfg.alerts,
            dropdownOpen: dropdownOpen, enabled: Set(cfg.enabledModules), expanded: viewers.expanded(dashboard: []),
            slowDue: slowDue, hasBattery: BatteryReader.hasBattery
        ))
    }

    private func tick() {
        guard !busy else { return }
        Signpost.measure("monitorTick") {
            let plan = makePlan()
            guard plan.needsSample else { timer?.invalidate(); timer = nil; return }
            busy = true
            let config = services.config, dropdown = dropdownOpen, token = applyToken
            if dropdown { lastDropdownSample = Date() }
            Task {
                let pass = await sampler.sample(plan: plan, config: config, dropdown: dropdown)
                guard token == applyToken else { return }
                busy = false
                if let pass { apply(pass.shadow, plan: pass.plan, procs: pass.processes, evaluateAlerts: true) }
            }
        }
    }

    static func update<Store: AnyObject, Value: Equatable>(_ store: Store, _ path: ReferenceWritableKeyPath<Store, Value>, _ new: Value) {
        if store[keyPath: path] != new { store[keyPath: path] = new }
    }

    private func apply(_ s: MonitorShadow, plan: SamplePlan?, procs: [ProcessRow]?, evaluateAlerts: Bool) {
        let full = dropdownOpen || plan == nil
        if full || plan?.cpu == true {
            Self.update(cpu, \.sample, s.cpu); Self.update(cpu, \.total, s.cpuTotal)
            if full { Self.update(cpu, \.user, s.cpuUser); Self.update(cpu, \.system, s.cpuSystem) }
        }
        if full || plan?.memory == true { Self.update(memory, \.sample, s.memory) }
        if let procs {
            if isExpanded(.cpu) { cpu.processes = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(8)) }
            if isExpanded(.memory) { memory.processes = Array(procs.sorted { $0.memory > $1.memory }.prefix(8)) }
        }
        if full || plan?.gpu == true { Self.update(gpu, \.sample, s.gpu); if full { Self.update(gpu, \.history, s.gpuHistory) } }
        if full || plan?.disk == true { Self.update(disk, \.sample, s.disk) }
        if full || plan?.network == true {
            Self.update(network, \.sample, s.network)
            if full {
                Self.update(network, \.download, s.netDown); Self.update(network, \.upload, s.netUp)
                if plan?.network == true { network.refreshPublicIP() }
            }
        }
        if full || plan?.sensors != nil {
            Self.update(sensors, \.sample, s.sensors)
            if full { Self.update(sensors, \.cpuHistory, s.sensorCPU); Self.update(sensors, \.gpuHistory, s.sensorGPU) }
        }
        if full || plan?.battery != nil { Self.update(battery, \.sample, s.battery) }
        services.renderer.refresh()
        tickExtras()
        if evaluateAlerts { onSample?() }
    }

    private func tickExtras() {
        guard isExpanded(.network), !extrasBusy else { return }
        let host = services.config.network.pingHost, now = Date()
        let doPing = now.timeIntervalSince(lastPing) > SamplerTiming.pingInterval
        let doTop = now.timeIntervalSince(lastTop) > SamplerTiming.nettopInterval
        guard doPing || doTop else { return }
        extrasBusy = true
        if doPing { lastPing = now }
        if doTop { lastTop = now }
        Task { [weak self] in
            async let topTask = doTop ? NetworkReader.topProcesses() : []
            async let pingTask = doPing ? NetworkReader.ping(host) : nil
            let (procs, latency) = await (topTask, pingTask)
            guard let self else { return }
            if doTop && self.isExpanded(.network) { self.network.processes = Array(procs.prefix(8)) }
            if doPing { self.network.latency = latency }
            self.extrasBusy = false
        }
    }

    func refreshLauncherIfStale() {
        let now = Date()
        guard !launcherInFlight, now.timeIntervalSince(lastLauncherRequest) > 2 else { return }
        lastLauncherRequest = now; launcherInFlight = true
        Task { [weak self] in
            guard let self else { return }
            let (sample, stale) = await self.sampler.launcherReading()
            guard stale.cpu || stale.disk || stale.network else { self.finishLauncherSample(sample); return }
            var first = sample; first.isComplete = false
            if stale.cpu { first.cpu = nil }
            if stale.disk, var d = first.disk { d.readRate = 0; d.writeRate = 0; first.disk = d; first.diskRatesPending = true }
            if stale.network, var n = first.network { n.inRate = 0; n.outRate = 0; first.network = n; first.networkRatesPending = true }
            self.launcherCache = first
            try? await Task.sleep(for: .milliseconds(400))
            self.finishLauncherSample(await self.sampler.launcherRates(sample, stale: stale))
        }
    }

    private func finishLauncherSample(_ sample: LauncherSample) {
        launcherCache = sample; launcherInFlight = false
        if let net = sample.network { network.refreshPublicIP(for: net) }
    }

    func refreshWeatherIfStale() {
        let w = services.weather
        if w.hasLocation, w.lastUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true { w.refresh(force: true) }
    }

    var launcherCPU: CPUSample? { launcherCache?.cpu ?? (cpu.total.values.isEmpty ? nil : cpu.sample) }
    var launcherMemory: MemorySample? { launcherCache?.memory ?? (memory.sample.total == 0 ? nil : memory.sample) }
    var launcherGPU: GPUSample? { launcherCache?.gpu ?? (gpu.history.values.isEmpty ? nil : gpu.sample) }
    var launcherDisk: DiskSample? { launcherCache?.disk ?? (disk.sample.volumes.isEmpty ? nil : disk.sample) }
    var launcherNetwork: NetworkSample? { launcherCache?.network ?? (network.download.values.isEmpty ? nil : network.sample) }
    var launcherSensors: SensorsSample? { launcherCache?.sensors ?? (sensors.cpuHistory.values.isEmpty ? nil : sensors.sample) }
    var launcherBattery: BatterySample? { launcherCache?.battery ?? (battery.sample.present ? battery.sample : nil) }
    var diskRatesPending: Bool { launcherCache?.diskRatesPending ?? false }
    var networkRatesPending: Bool { launcherCache?.networkRatesPending ?? false }

    func cachedTopProcesses() -> [ProcessRow] {
        if !fetchingProcesses, Date().timeIntervalSince(processesTaken) > 2 {
            fetchingProcesses = true
            Task { [weak self] in
                guard let self else { return }
                self.cachedProcesses = await self.sampler.processes()
                self.processesTaken = Date(); self.fetchingProcesses = false
            }
        }
        return cachedProcesses
    }
}
