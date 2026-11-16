import AppKit
import Combine
import SwiftUI
import XCastKit

/// System Monitor (formerly the standalone Statline app): live system stats in XCast's menu bar
/// item, a dashboard with details for every section, threshold notifications, and launcher
/// cards for each reading.
@MainActor
public final class MonitorModule: XCastModule {
    public let id = "monitor"
    public let name = "System Monitor"
    public let summary = "Live CPU, memory, disk, network, temperature, battery and weather stats in the menu bar, with a dashboard one click away."
    public let symbol = "gauge.with.dots.needle.67percent"
    public let color = Color.green

    private var presenter: DashboardPresenter?
    private var readings: LauncherReadings?
    private var cancellables = Set<AnyCancellable>()
    private let menuController = MenuController()

    private var settings: AppSettings { .shared }

    public init() {}

    // MARK: Lifecycle

    public func start() {
        guard presenter == nil else { return }
        let presenter = DashboardPresenter()
        self.presenter = presenter
        readings = LauncherReadings()
        menuController.module = self

        Monitor.shared.start()
        AlertManager.shared.start()
        WeatherStore.shared.start()
        CalendarStore.shared.start()
        presenter.setStatusItemVisible(settings.config.statusItem)
        if settings.config.time.showEvents { CalendarStore.shared.reload() }

        settings.$config
            .map(\.statusItem)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                self?.presenter?.setStatusItemVisible(visible)
            }
            .store(in: &cancellables)
    }

    public func stop() {
        guard let presenter else { return }
        cancellables.removeAll()
        presenter.teardown()
        self.presenter = nil
        Monitor.shared.stop()
        AlertManager.shared.stop()
        WeatherStore.shared.stop()
        CalendarStore.shared.stop()
        readings = nil
        menuController.module = nil
    }

    // MARK: Actions

    func showDashboard(expanding kind: ModuleKind? = nil) {
        presenter?.showDashboard(expanding: kind)
    }

    var isStatusItemVisible: Bool { settings.config.statusItem }

    func setStatusItemVisible(_ visible: Bool) {
        settings.config.statusItem = visible
    }

    // MARK: Launcher

    static let keywords = ["statline", "istat", "istat menus", "system monitor", "stats", "activity", "performance"]

    public func commands() -> [ModuleCommand] {
        readings?.refreshIfStale()
        var list = [dashboardCommand()]
        list += metricCommands()
        list.append(processesCommand(byMemory: false))
        list.append(processesCommand(byMemory: true))
        let visible = isStatusItemVisible
        list.append(command("menu-bar", visible ? "Hide System Monitor Stats from Menu Bar" : "Show System Monitor Stats in Menu Bar",
                            symbol: "menubar.rectangle", keywords: Self.keywords + ["menu bar", "status item", "toggle"]) { [weak self] in
            self?.setStatusItemVisible(!visible)
            return visible ? "System Monitor is still in XCast’s menu" : "System Monitor stats are in the menu bar"
        })
        list.append(command("settings", "System Monitor Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "alerts", "notifications"]) { [weak self] in
            self?.openSettings()
            return nil
        })
        return list
    }

    /// Plain words for a reading ("ram", "temp", "my ip", "wifi") put its card at the top.
    public func results(for query: String) -> [ModuleCommand] {
        let ids = Self.metricIDs(for: query)
        guard !ids.isEmpty else { return [] }
        readings?.refreshIfStale()
        let all = metricCommands()
        return ids.compactMap { id in all.first { $0.id == id } }
    }

    nonisolated static let metricWords: [(id: String, words: [String])] = [
        ("cpu", ["cpu", "processor", "load", "cpu usage", "cpu load"]),
        ("memory", ["ram", "memory", "mem", "swap", "memory usage", "memory pressure"]),
        ("gpu", ["gpu", "graphics", "gpu usage"]),
        ("disk", ["disk", "disk space", "storage", "ssd", "free space", "drive", "hard drive"]),
        ("network", ["network", "net", "internet", "bandwidth", "speed", "network speed", "download", "upload",
                     "wifi", "wi-fi", "wi fi", "ssid", "ethernet"]),
        ("battery", ["battery", "batt", "charge", "charging", "battery level"]),
        ("temperature", ["temp", "temperature", "temps", "heat", "thermal", "fan", "fans", "fan speed", "sensors", "cpu temp"]),
        ("weather", ["weather", "forecast", "rain", "outside"]),
        ("ip", ["ip", "ip address", "my ip", "public ip", "local ip", "what's my ip", "whats my ip", "what is my ip",
                "router", "ip addr"]),
    ]

    /// Exact words or phrases, or the start of a single word once three letters are typed ("bat", "weat").
    nonisolated static func metricIDs(for query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "?", with: "")
        guard q.count >= 2 else { return [] }
        return metricWords.filter { entry in
            entry.words.contains { word in word == q || (q.count >= 3 && !word.contains(" ") && word.hasPrefix(q)) }
        }.map(\.id)
    }

    private func dashboardCommand() -> ModuleCommand {
        ModuleCommand(id: "dashboard", title: "System Monitor", subtitle: "Live stats for your Mac", symbol: symbol, color: color,
                      keywords: Self.keywords + ["dashboard", "monitor", "system", "stats"],
                      action: monitorAction(selecting: nil))
    }

    private func monitorAction(selecting kind: ModuleKind?) -> ModuleCommand.Action {
        .liveList(title: "System Monitor", placeholder: "Filter System Monitor…",
                  live: ModuleLiveList(refreshInterval: 1, initialSelection: kind?.rawValue,
                                       didAppear: { Monitor.shared.setLauncherViewing(true) },
                                       didDisappear: {
                                           Monitor.shared.setLauncherViewing(false)
                                           Monitor.shared.releaseDropdownData()
                                       })) { [weak self] in
            self?.railCommands() ?? []
        }
    }

    private static let railColors: [ModuleKind: Color] = [
        .cpu: .blue, .gpu: .purple, .memory: .orange, .disk: .gray, .network: .cyan,
        .sensors: .red, .battery: .green, .time: .indigo, .weather: .teal,
    ]

    private func railCommands() -> [ModuleCommand] {
        let monitor = Monitor.shared
        let config = settings.config
        let kinds = config.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        let heading = MonitorRail.heading(Health.issues(kinds: kinds))
        return kinds.map { kind in
            let entry: MonitorRailEntry
            switch kind {
            case .cpu: entry = MonitorRail.cpu(monitor.cpu.sample)
            case .gpu: entry = MonitorRail.gpu(monitor.gpu.sample)
            case .memory: entry = MonitorRail.memory(monitor.memory.sample)
            case .disk: entry = MonitorRail.disk(monitor.disk.sample, volumePath: config.disk.volumePath)
            case .network: entry = MonitorRail.network(monitor.network.sample, bits: config.network.useBits)
            case .sensors: entry = MonitorRail.sensors(monitor.sensors.sample, unit: config.tempUnit)
            case .battery: entry = MonitorRail.battery(monitor.battery.sample)
            case .time: entry = MonitorRail.time(Date())
            case .weather: entry = MonitorRail.weather(WeatherStore.shared, unit: config.tempUnit)
            }
            return ModuleCommand(
                id: kind.rawValue, title: kind.title, subtitle: entry.subtitle, symbol: kind.symbol,
                color: Self.railColors[kind] ?? color, keywords: Self.keywords, accessory: entry.value,
                action: .run { AppActions.openActivityMonitor(); return nil },
                extraActions: [ModuleAction("Copy \(kind.title) Value", symbol: "doc.on.doc") {
                    Pasteboard.copy(entry.value)
                    return "Copied \(entry.value)"
                }],
                section: heading, detailView: { AnyView(MonitorDetail(kind: kind)) })
        }
    }

    // MARK: Metric cards

    private var unit: TempUnit { settings.config.tempUnit }
    private var bits: Bool { settings.config.network.useBits }

    private func metricCommands() -> [ModuleCommand] {
        var list = [cpuMetric(), memoryMetric(), gpuMetric(), diskMetric(), networkMetric()]
        if BatteryReader.hasBattery { list.append(batteryMetric()) }
        list += [temperatureMetric(), weatherMetric(), ipMetric()]
        return list
    }

    private func metric(_ id: String, _ title: String, value: String, caption: String, subtitle: String?,
                        symbol: String, keywords: [String], copy: String? = nil, expanding kind: ModuleKind?,
                        extra: [ModuleAction] = []) -> ModuleCommand {
        var actions = extra
        if let copy {
            actions.insert(ModuleAction("Copy \(title)", symbol: "doc.on.doc") {
                Pasteboard.copy(copy)
                return "Copied \(copy)"
            }, at: 0)
        }
        actions.append(ModuleAction("Open Activity Monitor", symbol: "waveform.path.ecg") {
            AppActions.openActivityMonitor()
            return nil
        })
        return ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                             keywords: keywords + Self.keywords,
                             action: monitorAction(selecting: kind),
                             extraActions: actions, display: .metric(value: value, caption: caption))
    }

    private func cpuMetric() -> ModuleCommand {
        let words = ["cpu", "processor", "load", "usage"]
        guard let c = readings?.cpu else {
            return metric("cpu", "CPU Usage", value: "…", caption: "CPU", subtitle: "Measuring…",
                          symbol: ModuleKind.cpu.symbol, keywords: words, expanding: .cpu)
        }
        let load = c.loadAverage.first.map { String(format: "%.2f", $0) } ?? "—"
        let subtitle = "Apps \(Fmt.percent(c.user + c.nice)) · System \(Fmt.percent(c.system)) · Load \(load) · Up \(Fmt.duration(c.uptime))"
        return metric("cpu", "CPU Usage", value: Fmt.percent(c.total), caption: "CPU", subtitle: subtitle,
                      symbol: ModuleKind.cpu.symbol, keywords: words, copy: Fmt.percent(c.total), expanding: .cpu)
    }

    private func memoryMetric() -> ModuleCommand {
        let words = ["memory", "ram", "swap", "pressure"]
        guard let m = readings?.memory, m.total > 0 else {
            return metric("memory", "Memory Usage", value: "…", caption: "Memory", subtitle: nil,
                          symbol: ModuleKind.memory.symbol, keywords: words, expanding: .memory)
        }
        let subtitle = "\(Fmt.memory(m.used)) of \(Fmt.memory(m.total)) · Pressure \(m.pressureName) · Swap \(Fmt.memory(m.swapUsed))"
        return metric("memory", "Memory Usage", value: Fmt.percent(m.usage), caption: "Memory", subtitle: subtitle,
                      symbol: ModuleKind.memory.symbol, keywords: words, copy: Fmt.percent(m.usage), expanding: .memory)
    }

    private func gpuMetric() -> ModuleCommand {
        let words = ["gpu", "graphics"]
        guard let g = readings?.gpu else {
            return metric("gpu", "GPU Usage", value: "…", caption: "GPU", subtitle: nil,
                          symbol: ModuleKind.gpu.symbol, keywords: words, expanding: .gpu)
        }
        var parts = [g.name + (g.coreCount.map { " · \($0) cores" } ?? "")]
        if let used = g.memoryUsed { parts.append("\(Fmt.memory(used)) in use") }
        return metric("gpu", "GPU Usage", value: Fmt.percent(g.utilization), caption: "GPU",
                      subtitle: parts.joined(separator: " · "), symbol: ModuleKind.gpu.symbol, keywords: words,
                      copy: Fmt.percent(g.utilization), expanding: .gpu)
    }

    private func diskMetric() -> ModuleCommand {
        let words = ["disk", "storage", "ssd", "free space", "drive", "volume"]
        guard let d = readings?.disk, let v = d.volume(for: settings.config.disk.volumePath) else {
            return metric("disk", "Disk Space", value: "…", caption: "Free", subtitle: nil,
                          symbol: ModuleKind.disk.symbol, keywords: words, expanding: .disk)
        }
        var subtitle = "\(v.name) · \(Fmt.percent(v.usage)) of \(Fmt.bytes(v.total)) used"
        if !(readings?.diskRatesPending ?? false) {
            subtitle += " · Read \(Fmt.rate(d.readRate)) · Write \(Fmt.rate(d.writeRate))"
        }
        return metric("disk", "Disk Space", value: Fmt.bytes(v.available), caption: "Free", subtitle: subtitle,
                      symbol: ModuleKind.disk.symbol, keywords: words, copy: "\(Fmt.bytes(v.available)) free", expanding: .disk)
    }

    private func networkMetric() -> ModuleCommand {
        let words = ["network", "internet", "speed", "bandwidth", "download", "upload", "wifi", "wi-fi", "ethernet"]
        guard let n = readings?.network else {
            return metric("network", "Network Speed", value: "…", caption: "↓ Download  ↑ Upload", subtitle: nil,
                          symbol: ModuleKind.network.symbol, keywords: words, expanding: .network)
        }
        var parts: [String] = []
        if n.primary == nil {
            parts.append("Offline")
        } else if let w = n.wifi {
            parts.append("Wi-Fi " + (w.ssid.map { "“\($0)”" } ?? "(name needs Location access)"))
            parts.append("\(w.rssi) dBm, \(Self.signalWord(w.rssi))")
        } else if let name = n.primaryDisplayName {
            parts.append(name)
        }
        if let ip = n.primaryInterface?.ipv4.first { parts.append(ip) }
        let pending = readings?.networkRatesPending ?? false
        let value = pending ? "…" : "↓ \(Fmt.rate(n.inRate, bits: bits))  ↑ \(Fmt.rate(n.outRate, bits: bits))"
        return metric("network", "Network Speed", value: value, caption: "↓ Download  ↑ Upload",
                      subtitle: parts.joined(separator: " · "), symbol: ModuleKind.network.symbol, keywords: words,
                      copy: pending ? nil : value, expanding: .network)
    }

    private func batteryMetric() -> ModuleCommand {
        let words = ["battery", "charge", "charging", "power"]
        guard let b = readings?.battery, b.present else {
            return metric("battery", "Battery", value: "…", caption: "Battery", subtitle: nil,
                          symbol: ModuleKind.battery.symbol, keywords: words, expanding: .battery)
        }
        var parts: [String] = []
        if b.isCharging, let t = b.timeToFull {
            parts.append("Full in \(Fmt.minutes(t))")
        } else if !b.isPluggedIn {
            parts.append(b.timeToEmpty.map { "\(Fmt.minutes($0)) left" } ?? "Calculating time left…")
        } else {
            parts.append("Plugged in")
        }
        if let c = b.condition { parts.append("Condition \(c)") }
        if b.lowPowerMode { parts.append("Low Power Mode") }
        return metric("battery", "Battery", value: Fmt.percent(b.percent), caption: b.stateText,
                      subtitle: parts.joined(separator: " · "), symbol: b.symbol, keywords: words,
                      copy: Fmt.percent(b.percent), expanding: .battery)
    }

    private func temperatureMetric() -> ModuleCommand {
        let words = ["temperature", "temp", "heat", "thermal", "fan", "sensors"]
        guard let s = readings?.sensors, s.cpu != nil || s.gpu != nil else {
            return metric("temperature", "Temperature", value: "—", caption: "CPU",
                          subtitle: readings?.sensors == nil ? "Measuring…" : "No temperature sensors found",
                          symbol: ModuleKind.sensors.symbol, keywords: words, expanding: .sensors)
        }
        var parts: [String] = []
        if let g = s.gpu { parts.append("GPU \(Fmt.temperature(g, unit: unit))") }
        if let d = s.ssd { parts.append("SSD \(Fmt.temperature(d, unit: unit))") }
        if let f = s.fans.first { parts.append(Fmt.rpm(f.rpm)) }
        if let p = s.systemPower { parts.append(String(format: "%.0f W", p)) }
        let value = Fmt.temperature(s.cpu ?? s.gpu, unit: unit)
        let word = Health.temperatureWord(s.cpu ?? s.gpu)
        return metric("temperature", "Temperature", value: value, caption: s.cpu != nil ? "CPU · \(word)" : "GPU · \(word)",
                      subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "), symbol: ModuleKind.sensors.symbol,
                      keywords: words, copy: value, expanding: .sensors)
    }

    private func weatherMetric() -> ModuleCommand {
        let words = ["weather", "forecast", "rain", "outside"]
        let store = WeatherStore.shared
        guard store.hasLocation else {
            return ModuleCommand(id: "weather", title: "Weather", subtitle: "Choose a city in System Monitor settings",
                                 symbol: ModuleKind.weather.symbol, color: color, keywords: words + Self.keywords,
                                 action: .run { [weak self] in
                                     self?.openSettings()
                                     return nil
                                 },
                                 display: .metric(value: "—", caption: "No location"))
        }
        guard let c = store.current else {
            return metric("weather", "Weather", value: "…", caption: "Weather",
                          subtitle: store.error ?? "Loading from Open-Meteo…", symbol: ModuleKind.weather.symbol,
                          keywords: words, expanding: nil)
        }
        var parts: [String] = []
        if !store.placeName.isEmpty { parts.append(store.placeName) }
        if let d = store.daily.first {
            parts.append("High \(Fmt.temperature(d.high, unit: unit)) / Low \(Fmt.temperature(d.low, unit: unit))")
            parts.append("Rain \(d.precipitationChance)%")
        }
        parts.append("Feels like \(Fmt.temperature(c.apparent, unit: unit))")
        let value = Fmt.temperature(c.temperature, unit: unit)
        let caption = WeatherCode.description(c.code)
        let kind: ModuleKind? = settings.config.weather.enabled ? .weather : nil
        return metric("weather", "Weather", value: value, caption: caption, subtitle: parts.joined(separator: " · "),
                      symbol: WeatherCode.symbol(c.code, isDay: c.isDay), keywords: words,
                      copy: "\(value) \(caption)", expanding: kind)
    }

    private func ipMetric() -> ModuleCommand {
        let words = ["ip", "ip address", "my ip", "public ip", "local ip", "router", "address"]
        let n = readings?.network
        let local = n?.primaryInterface?.ipv4.first
        let fetchPublic = settings.config.network.fetchPublicIP
        let publicIP = readings?.currentPublicIP
        var parts: [String] = []
        if fetchPublic { parts.append("Public \(publicIP ?? "…")") }
        if let router = n?.router { parts.append("Router \(router)") }
        if let name = n?.primaryDisplayName { parts.append(name) }
        var extra: [ModuleAction] = []
        if let publicIP {
            extra.append(ModuleAction("Copy Public IP Address", symbol: "globe") {
                Pasteboard.copy(publicIP)
                return "Copied \(publicIP)"
            })
        }
        if let local {
            extra.append(ModuleAction("Copy Local IP Address", symbol: "doc.on.doc") {
                Pasteboard.copy(local)
                return "Copied \(local)"
            })
        }
        extra.append(ModuleAction("Show Network Details", symbol: ModuleKind.network.symbol) { [weak self] in
            self?.showDashboard(expanding: .network)
            return nil
        })
        let value = local ?? (n == nil ? "…" : "Offline")
        let primaryCopy = local ?? publicIP
        return ModuleCommand(id: "ip", title: "IP Address", subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "),
                             symbol: "point.3.connected.trianglepath.dotted", color: color,
                             keywords: words + Self.keywords,
                             action: .run { [weak self] in
                                 guard let primaryCopy else {
                                     self?.showDashboard(expanding: .network)
                                     return nil
                                 }
                                 Pasteboard.copy(primaryCopy)
                                 return "Copied \(primaryCopy)"
                             },
                             extraActions: extra, display: .metric(value: value, caption: local != nil ? "Local" : "IP"))
    }

    nonisolated static func signalWord(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: return "excellent"
        case (-67)...: return "good"
        case (-75)...: return "fair"
        default: return "weak"
        }
    }

    // MARK: Processes

    private func processesCommand(byMemory: Bool) -> ModuleCommand {
        let title = byMemory ? "Top Processes by Memory" : "Top Processes"
        return ModuleCommand(id: byMemory ? "processes-memory" : "processes", title: title,
                             subtitle: byMemory ? "Using the most memory" : "Using the most CPU",
                             symbol: byMemory ? "memorychip" : "list.number", color: color,
                             keywords: ["processes", "top", "apps", "kill", "quit", "task manager", "activity monitor",
                                        byMemory ? "memory" : "cpu", byMemory ? "ram" : "usage"] + Self.keywords,
                             action: .list(title: title, placeholder: "Search processes…") { [weak self] in
            self?.processCommands(byMemory: byMemory) ?? []
        })
    }

    private func processCommands(byMemory: Bool) -> [ModuleCommand] {
        guard let readings else { return [] }
        let rows = readings.topProcesses()
            .sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }
            .prefix(40)
        return rows.map { row in
            let app = NSRunningApplication(processIdentifier: row.pid)
            let cpu = String(format: "%.1f%%", row.cpu)
            let memory = Fmt.memory(row.memory)
            var detail = "PID \(row.pid)\nCPU \(cpu)\nMemory \(memory)"
            if let path = app?.bundleURL?.path ?? Self.executablePath(row.pid) { detail += "\n\n\(path)" }
            let name = row.name
            let pid = row.pid
            return ModuleCommand(
                id: "proc-\(pid)", title: name, subtitle: byMemory ? "\(memory) · \(cpu) CPU" : "\(cpu) CPU · \(memory)",
                symbol: "gearshape", color: .gray, iconPath: app?.bundleURL?.path,
                keywords: ["\(pid)"], accessory: byMemory ? memory : cpu,
                action: .run {
                    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                        app.activate()
                    } else {
                        AppActions.openActivityMonitor()
                    }
                    return nil
                },
                extraActions: [
                    ModuleAction("Quit Process", symbol: "xmark.circle") { Self.quit(pid: pid, name: name, force: false) },
                    ModuleAction("Force Quit Process", symbol: "xmark.octagon") { Self.quit(pid: pid, name: name, force: true) },
                    ModuleAction("Copy Process ID", symbol: "number") {
                        Pasteboard.copy("\(pid)")
                        return "Copied \(pid)"
                    },
                ],
                detail: detail)
        }
    }

    nonisolated static func quit(pid: pid_t, name: String, force: Bool) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited {
            if force ? app.forceTerminate() : app.terminate() { return force ? "Force quit \(name)" : "Quit \(name)" }
        }
        if kill(pid, force ? SIGKILL : SIGTERM) == 0 { return force ? "Force quit \(name)" : "Quit \(name)" }
        return errno == EPERM ? "\(name) belongs to another user" : "Couldn’t quit \(name)"
    }

    nonisolated static func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                      keywords: keywords, action: .run(run))
    }

    // MARK: Menu and settings

    public func menuItems() -> [NSMenuItem] {
        guard presenter != nil else { return [] }
        return [menuController.makeItem(title: name, symbol: symbol)]
    }

    public func settingsView() -> AnyView? {
        AnyView(MonitorSettingsView())
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.location, reason: "Show local weather and the name of your Wi-Fi network.", required: false),
            ModulePermission(.calendar, reason: "List upcoming events in the dashboard’s Time section.", required: false),
            ModulePermission(.notifications, reason: "Alert you when CPU, memory, temperature, battery or disk space cross your limits.",
                             required: false),
        ]
    }

    /// Readings summary for XCast's menu, from whatever was measured last.
    fileprivate func menuSummary() -> String? {
        readings?.refreshIfStale()
        guard let readings else { return nil }
        var parts: [String] = []
        if let c = readings.cpu { parts.append("CPU \(Fmt.percent(c.total))") }
        if let m = readings.memory, m.total > 0 { parts.append("Memory \(Fmt.percent(m.usage))") }
        if let t = readings.sensors?.cpu { parts.append(Fmt.temperature(t, unit: unit)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The "System Monitor" submenu in XCast's menu. Rebuilt each time it opens.
@MainActor
private final class MenuController: NSObject, NSMenuDelegate {
    weak var module: MonitorModule?

    func makeItem(title: String, symbol: String) -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.submenu = sub
        build(sub)
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        build(menu)
    }

    private func build(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else {
            let off = NSMenuItem(title: "Turned off", action: nil, keyEquivalent: "")
            off.isEnabled = false
            menu.addItem(off)
            return
        }
        if let summary = module.menuSummary() {
            let info = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            menu.addItem(.separator())
        }
        add(menu, "Show Dashboard", #selector(showDashboard), symbol: "gauge.with.dots.needle.67percent")
        let toggle = add(menu, "Show Stats in Menu Bar", #selector(toggleStatusItem))
        toggle.state = module.isStatusItemVisible ? .on : .off
        add(menu, "Open Activity Monitor", #selector(openActivityMonitor), symbol: "waveform.path.ecg")
        menu.addItem(.separator())
        add(menu, "System Monitor Settings…", #selector(openSettings))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }

    @objc private func showDashboard() { module?.showDashboard() }
    @objc private func toggleStatusItem() {
        guard let module else { return }
        module.setStatusItemVisible(!module.isStatusItemVisible)
    }
    @objc private func openActivityMonitor() { AppActions.openActivityMonitor() }
    @objc private func openSettings() { module?.openSettings() }
}

enum Pasteboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
