import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class MonitorModule: XCastModule {
    public let id = "monitor"
    public let name = "System Monitor"
    public let summary = "Live CPU, memory, disk, network, temperature, battery and weather stats in the menu bar, with a dashboard one click away."
    public let symbol = "gauge.with.dots.needle.67percent"
    public let color = Color.green

    let context: ModuleContext
    let services: MonitorServices
    var presenter: DashboardPresenter?
    var readings: LauncherReadings?
    var cancellables = Set<AnyCancellable>()
    let menuController = MenuController()

    var settings: MonitorConfig { services.settings }

    public init(context: ModuleContext) {
        self.context = context
        services = MonitorServices(context: context, moduleID: "monitor")
    }

    public func start() {
        guard presenter == nil else { return }
        let presenter = DashboardPresenter(services: services)
        self.presenter = presenter
        readings = LauncherReadings(services: services)
        menuController.module = self

        services.monitor.start()
        services.alerts.start()
        services.weather.start()
        services.calendar.start()
        presenter.setStatusItemVisible(settings.value.statusItem)

        settings.$value
            .map(\.statusItem)
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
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
        services.monitor.stop()
        services.alerts.stop()
        services.weather.stop()
        services.calendar.stop()
        readings = nil
        menuController.module = nil
    }

    public func releaseMemory() {
        readings?.releaseMemory()
        services.monitor.releaseDropdownData()
    }

    func showDashboard(expanding kind: ModuleKind? = nil) {
        context.host.openWorkspace(id)
    }

    public func livePills() -> [ModuleLivePill] {
        let kinds = settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        let issues = Health.issues(kinds: kinds, services: services)
        guard let first = issues.first else { return [] }
        return [
            ModuleLivePill(
                id: "monitor-alert-\(first.kind.rawValue)",
                moduleID: id,
                title: first.kind.title,
                subtitle: first.text,
                symbol: first.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                tint: first.status.color,
                priority: 55,
                openAction: { [weak self] in
                    guard let self else { return }
                    self.context.host.openWorkspace(self.id)
                }
            )
        ]
    }

    public func workspace() -> ModuleWorkspace? {
        let services = self.services
        return ModuleWorkspace(
            id: id,
            title: "System Monitor",
            symbol: symbol,
            tint: XCastAccent.monitor,
            subtitle: "Live CPU, GPU, memory, disk, network, sensors, battery and weather",
            footerHints: [
                HostedEditor.FooterHint(keys: "⌘,", label: "Settings")
            ],
            makeView: { AnyView(MonitorWorkspaceView(services: services)) }
        )
    }

    var isStatusItemVisible: Bool { settings.value.statusItem }

    func setStatusItemVisible(_ visible: Bool) {
        settings.value.statusItem = visible
    }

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
            self?.services.openSettings()
            return nil
        })
        return list
    }

    public func results(for query: String) -> [ModuleCommand] {
        let ids = Self.metricIDs(for: query)
        guard !ids.isEmpty else { return [] }
        readings?.refreshIfStale()
        if ids.contains("weather") { readings?.refreshWeatherIfStale() }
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

    nonisolated static func metricIDs(for query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "?", with: "")
        guard q.count >= 2 else { return [] }
        return metricWords.filter { entry in
            entry.words.contains { word in word == q || (q.count >= 3 && !word.contains(" ") && word.hasPrefix(q)) }
        }.map(\.id)
    }

    func dashboardCommand() -> ModuleCommand {
        ModuleCommand(id: "dashboard", title: "System Monitor", subtitle: "Live stats for your Mac", icon: .symbol(symbol, color),
                      keywords: Self.keywords + ["dashboard", "monitor", "system", "stats"],
                      action: monitorAction(selecting: nil))
    }

    func monitorAction(selecting kind: ModuleKind?) -> ModuleCommand.Action {
        .liveList(title: "System Monitor", placeholder: "Filter System Monitor…",
                  live: ModuleLiveList(refreshInterval: 1, initialSelection: kind?.rawValue,
                                       didAppear: { [monitor = services.monitor] in monitor.setLauncherViewing(true) },
                                       didDisappear: { [monitor = services.monitor] in
                                           monitor.setLauncherViewing(false)
                                           monitor.releaseDropdownData()
                                       })) { [weak self] in
            self?.railCommands() ?? []
        }
    }

    static let railColors: [ModuleKind: Color] = [
        .cpu: .blue, .gpu: .purple, .memory: .orange, .disk: .gray, .network: .cyan,
        .sensors: .red, .battery: .green, .time: .indigo, .weather: .teal,
    ]

    func railCommands() -> [ModuleCommand] {
        let monitor = services.monitor
        let config = settings.value
        let kinds = config.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        let heading = MonitorRail.heading(Health.issues(kinds: kinds, services: services))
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
            case .weather: entry = MonitorRail.weather(services.weather, unit: config.tempUnit)
            }
            let services = self.services
            return ModuleCommand(id: kind.rawValue, title: kind.title, subtitle: entry.subtitle,
                                 icon: .symbol(kind.symbol, Self.railColors[kind] ?? color), keywords: Self.keywords,
                                 action: .run { services.openActivityMonitor(); return nil })
                .accessory(entry.value)
                .extraActions([ModuleAction("Copy \(kind.title) Value", symbol: "doc.on.doc") {
                    Pasteboard.copy(entry.value)
                    return "Copied \(entry.value)"
                }])
                .section(heading)
                .detailView { AnyView(MonitorDetail(kind: kind).monitorEnvironment(services)) }
        }
    }

    var unit: TempUnit { settings.value.tempUnit }
    var bits: Bool { settings.value.network.useBits }

    nonisolated static func signalWord(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: return "excellent"
        case (-67)...: return "good"
        case (-75)...: return "fair"
        default: return "weak"
        }
    }

    func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

    public func menuItems() -> [NSMenuItem] {
        guard presenter != nil else { return [] }
        return [menuController.makeItem(title: name, symbol: symbol)]
    }

    public func settingsView() -> AnyView? {
        AnyView(MonitorSettingsView().monitorEnvironment(services))
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.location, reason: "Show local weather and the name of your Wi-Fi network.", required: false),
            ModulePermission(.calendar, reason: "List upcoming events in the dashboard’s Time section.", required: false),
            ModulePermission(.notifications, reason: "Alert you when CPU, memory, temperature, battery or disk space cross your limits.",
                             required: false),
        ]
    }

    func menuSummary() -> String? {
        readings?.refreshIfStale()
        guard let readings else { return nil }
        var parts: [String] = []
        if let c = readings.cpu { parts.append("CPU \(Fmt.percent(c.total))") }
        if let m = readings.memory, m.total > 0 { parts.append("Memory \(Fmt.percent(m.usage))") }
        if let t = readings.sensors?.cpu { parts.append(Fmt.temperature(t, unit: unit)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum Pasteboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
