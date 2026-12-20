import Combine
import Darwin
import Foundation
import Observation
import XCastKit

@Observable
@MainActor
final class Monitor {
    private struct State {
        let sampler = MonitorSampler()
        var timer: Timer?, reliefWork: Task<Void, Never>?, cancellables = Set<AnyCancellable>()
        var busy = false, extrasBusy = false, launcherInFlight = false, fetchingProcesses = false, fetchingIP = false
        var applyToken = 0, launcherViewCount = 0, lastPublicKey = "", cachedProcesses: [ProcessRow] = [], viewers = MonitorViewers()
        var lastPing = Date.distantPast, lastSlowAlertCheck = Date.distantPast, lastTop = Date.distantPast
        var lastDropdownSample = Date.distantPast, lastLauncherRequest = Date.distantPast, processesTaken = Date.distantPast, lastPublicFetch = Date.distantPast
    }

    @ObservationIgnored private unowned let services: MonitorServices
    @ObservationIgnored private var st = State()
    @ObservationIgnored var onSample: (() -> Void)?
    var shadow = MonitorShadow()
    var cpuProcesses: [ProcessRow] = []; var memoryProcesses: [ProcessRow] = []; var netProcesses: [NetProcessRow] = []
    var publicIP: String?; var latency: Double?
    var cpuPending = false; var diskRatesPending = false; var networkRatesPending = false
    var dropdownOpen: Bool { st.viewers.isOpen }
    init(services: MonitorServices) { self.services = services }

    func start() {
        guard st.cancellables.isEmpty else { return }
        services.settings.$value.map(\.interval).removeDuplicates().receive(on: RunLoop.main).sink { [weak self] i in Task { @MainActor in self?.schedule(i) } }.store(in: &st.cancellables)
        services.settings.$value.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in Task { @MainActor in self?.resumeIfSuspended() } }.store(in: &st.cancellables)
        tick()
    }

    private func resumeIfSuspended() { guard !st.cancellables.isEmpty, st.timer == nil else { return }; schedule(services.config.interval); tick() }
    func stop() { st.timer?.invalidate(); st.timer = nil; st.cancellables.removeAll(); st.viewers = MonitorViewers(); st.applyToken += 1; st.busy = false; releaseLauncherCache() }
    private func schedule(_ interval: Double) { st.timer?.invalidate(); let i = SamplerTiming.interval(interval, launcherViewing: st.viewers.launcherOpen); st.timer = MainThread.repeating(every: i, tolerance: SamplerTiming.tolerance(i)) { [weak self] in self?.tick() } }
    func setLauncherViewing(_ open: Bool) { st.launcherViewCount = max(0, st.launcherViewCount + (open ? 1 : -1)); let v = st.launcherViewCount > 0; updateViewers { $0.launcherOpen = v; if !v { $0.launcherFocus = nil } } }
    func setLauncherFocus(_ kind: ModuleKind?) { updateViewers { $0.launcherFocus = kind } }

    private func updateViewers(_ change: (inout MonitorViewers) -> Void) {
        let before = st.viewers; var after = before; change(&after); guard after != before else { return }
        st.viewers = after; resumeIfSuspended(); if after.launcherOpen != before.launcherOpen { schedule(services.config.interval) }
        guard after.isOpen else { return }; guard !before.isOpen else { tick(); tickExtras(); return }
        st.applyToken += 1; let token = st.applyToken; st.busy = false
        Task {
            let copy = await st.sampler.snapshot(); guard token == st.applyToken else { return }
            apply(copy, plan: nil, procs: nil, evaluateAlerts: false)
            if Date().timeIntervalSince(st.lastDropdownSample) >= SamplerTiming.reopenFreshness { tick() }; tickExtras()
        }
    }

    func releaseDropdownData() {
        guard !dropdownOpen else { return }
        cpuProcesses = []; memoryProcesses = []; netProcesses = []; st.reliefWork?.cancel()
        st.reliefWork = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { malloc_zone_pressure_relief(nil, 0) } }
    }

    func releaseLauncherCache() { st.cachedProcesses = []; st.processesTaken = .distantPast }
    func isExpanded(_ kind: ModuleKind) -> Bool { dropdownOpen && services.config.enabledModules.contains(kind) && st.viewers.expanded(dashboard: []).contains(kind) }
    func invalidateVolumes() { Task { await st.sampler.invalidateVolumes(); tick() } }
    func labelBecameVisible() { resumeIfSuspended(); tick() }

    private func tick() {
        guard !st.busy else { return }
        Signpost.measure("monitorTick") {
            let slowDue = Date().timeIntervalSince(st.lastSlowAlertCheck) >= 30; if slowDue { st.lastSlowAlertCheck = Date() }
            let cfg = services.config
            let plan = makeSamplePlan(SampleContext(labelVisible: services.renderer.isLabelVisible, metrics: cfg.menuBar.metrics, alerts: cfg.alerts,
                                                    dropdownOpen: dropdownOpen, enabled: Set(cfg.enabledModules), expanded: st.viewers.expanded(dashboard: []), slowDue: slowDue, hasBattery: BatteryReader.hasBattery))
            guard plan.needsSample else { st.timer?.invalidate(); st.timer = nil; return }
            st.busy = true; let dropdown = dropdownOpen, token = st.applyToken; if dropdown { st.lastDropdownSample = Date() }
            Task {
                let pass = await st.sampler.sample(plan: plan, config: cfg, dropdown: dropdown); guard token == st.applyToken else { return }
                st.busy = false; if let pass { apply(pass.shadow, plan: pass.plan, procs: pass.processes, evaluateAlerts: true) }
            }
        }
    }

    private func apply(_ s: MonitorShadow, plan: SamplePlan?, procs: [ProcessRow]?, evaluateAlerts: Bool) {
        if shadow != s { shadow = s }
        if let procs {
            if isExpanded(.cpu) { cpuProcesses = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(8)) }
            if isExpanded(.memory) { memoryProcesses = Array(procs.sorted { $0.memory > $1.memory }.prefix(8)) }
        }
        if dropdownOpen && plan?.network == true { refreshPublicIP() }
        services.renderer.refresh(); tickExtras(); if evaluateAlerts { onSample?() }
    }

    private func tickExtras() {
        guard isExpanded(.network), !st.extrasBusy else { return }
        let host = services.config.network.pingHost, now = Date()
        let doPing = now.timeIntervalSince(st.lastPing) > SamplerTiming.pingInterval, doTop = now.timeIntervalSince(st.lastTop) > SamplerTiming.nettopInterval
        guard doPing || doTop else { return }
        st.extrasBusy = true; if doPing { st.lastPing = now }; if doTop { st.lastTop = now }
        Task { [weak self] in
            async let topTask = doTop ? NetworkReader.topProcesses() : []; async let pingTask = doPing ? NetworkReader.ping(host) : nil
            let (procs, lat) = await (topTask, pingTask); guard let self else { return }
            if doTop && self.isExpanded(.network) { self.netProcesses = Array(procs.prefix(8)) }; if doPing { self.latency = lat }; self.st.extrasBusy = false
        }
    }

    func refreshPublicIP(force: Bool = false) {
        guard services.config.network.fetchPublicIP else { publicIP = nil; return }
        let net = shadow.network, key = (net.primary ?? "") + (net.primaryInterface?.ipv4.first ?? "")
        guard force || Date().timeIntervalSince(st.lastPublicFetch) > 900 || key != st.lastPublicKey, !st.fetchingIP, net.primary != nil else { return }
        st.fetchingIP = true; st.lastPublicKey = key; st.lastPublicFetch = Date()
        Task { [weak self] in
            var ip: String?
            if let url = URL(string: "https://api.ipify.org"), let (data, _) = try? await URLSession.shared.data(from: url),
               let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, s.count < 64 { ip = s }
            self?.publicIP = ip; self?.st.fetchingIP = false
        }
    }

    func refreshLauncherIfStale() {
        let now = Date(); guard !st.launcherInFlight, now.timeIntervalSince(st.lastLauncherRequest) > 2 else { return }
        st.lastLauncherRequest = now; st.launcherInFlight = true
        Task { [weak self] in
            guard let self else { return }
            let (first, stale) = await self.st.sampler.launcherReading(); self.shadow = first
            if stale.cpu || stale.disk || stale.network {
                self.cpuPending = stale.cpu; self.diskRatesPending = stale.disk; self.networkRatesPending = stale.network
                try? await Task.sleep(for: .milliseconds(400))
                self.shadow = await self.st.sampler.launcherRates(stale: stale)
                self.cpuPending = false; self.diskRatesPending = false; self.networkRatesPending = false
            }
            self.st.launcherInFlight = false; self.refreshPublicIP()
        }
    }

    func refreshWeatherIfStale() { let w = services.weather; if w.hasLocation, w.lastUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true { w.refresh(force: true) } }

    func cachedTopProcesses() -> [ProcessRow] {
        if !st.fetchingProcesses, Date().timeIntervalSince(st.processesTaken) > 2 {
            st.fetchingProcesses = true
            Task { [weak self] in guard let self else { return }; self.st.cachedProcesses = await self.st.sampler.processes(); self.st.processesTaken = Date(); self.st.fetchingProcesses = false }
        }
        return st.cachedProcesses
    }
}
