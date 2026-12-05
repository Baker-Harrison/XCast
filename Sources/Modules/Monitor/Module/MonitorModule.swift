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
    private var started = false, labelShown = false
    var cancellables = Set<AnyCancellable>()
    let menuController = MenuController()
    var settings: MonitorConfig { services.settings }

    public init(context: ModuleContext) {
        self.context = context
        services = MonitorServices(context: context, moduleID: "monitor")
    }

    public func start() {
        guard !started else { return }
        started = true
        menuController.module = self
        services.monitor.start(); services.alerts.start(); services.weather.start(); services.calendar.start()
        syncStatusItem(settings.value.statusItem)
        settings.$value.map(\.statusItem).removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] in self?.syncStatusItem($0) }.store(in: &cancellables)
    }

    public func stop() {
        guard started else { return }
        started = false
        cancellables.removeAll()
        syncStatusItem(false)
        services.monitor.stop(); services.alerts.stop(); services.weather.stop(); services.calendar.stop()
        menuController.module = nil
    }

    private func syncStatusItem(_ visible: Bool) {
        guard visible != labelShown else { return }
        labelShown = visible
        if visible { services.renderer.attach(); services.monitor.labelBecameVisible() } else { services.renderer.detach() }
    }

    public func releaseMemory() { services.monitor.releaseLauncherCache(); services.monitor.releaseDropdownData() }

    func showDashboard(expanding kind: ModuleKind? = nil) {
        if let kind { services.selectedKind = kind }
        context.host.openWorkspace(id)
    }

    public func livePills() -> [ModuleLivePill] {
        let kinds = settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        guard let first = Health.issues(kinds: kinds, services: services).first else { return [] }
        return [ModuleLivePill(
            id: "monitor-alert-\(first.kind.rawValue)", moduleID: id, title: first.kind.title, subtitle: first.text,
            symbol: first.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
            tint: first.status.color, priority: 55, openAction: { [weak self] in self?.showDashboard(expanding: first.kind) }
        )]
    }

    public func workspace() -> ModuleWorkspace? {
        let services = self.services
        return ModuleWorkspace(
            id: id, title: "System Monitor", symbol: symbol, tint: XCastAccent.monitor,
            subtitle: "Live CPU, GPU, memory, disk, network, sensors, battery and weather",
            footerHints: [HostedEditor.FooterHint(keys: "⌘,", label: "Settings")],
            makeView: { AnyView(MonitorWorkspaceView(services: services)) }
        )
    }

    var isStatusItemVisible: Bool { settings.value.statusItem }
    func setStatusItemVisible(_ visible: Bool) { settings.value.statusItem = visible }

    static let keywords = ["statline", "istat", "istat menus", "system monitor", "stats", "activity", "performance"]

    public func commands() -> [ModuleCommand] {
        services.monitor.refreshLauncherIfStale()
        let visible = isStatusItemVisible
        return [dashboardCommand()] + metricCommands() + [
            processesCommand(byMemory: false),
            processesCommand(byMemory: true),
            command("menu-bar", visible ? "Hide System Monitor Stats from Menu Bar" : "Show System Monitor Stats in Menu Bar",
                    symbol: "menubar.rectangle", keywords: Self.keywords + ["menu bar", "status item", "toggle"]) { [weak self] in
                self?.setStatusItemVisible(!visible)
                return visible ? "System Monitor is still in XCast’s menu" : "System Monitor stats are in the menu bar"
            },
            command("settings", "System Monitor Settings", symbol: "gearshape.fill",
                    keywords: Self.keywords + ["preferences", "options", "alerts", "notifications"]) { [weak self] in
                self?.services.openSettings(); return nil
            },
        ]
    }

    public func results(for query: String) -> [ModuleCommand] {
        let ids = Self.metricIDs(for: query)
        guard !ids.isEmpty else { return [] }
        services.monitor.refreshLauncherIfStale()
        if ids.contains("weather") { services.monitor.refreshWeatherIfStale() }
        let all = metricCommands()
        return ids.compactMap { id in all.first { $0.id == id } }
    }

    nonisolated static let metricWords: [(id: String, words: [String])] = [
        ("cpu", ["cpu", "processor", "load", "cpu usage", "cpu load"]),
        ("memory", ["ram", "memory", "mem", "swap", "memory usage", "memory pressure"]),
        ("gpu", ["gpu", "graphics", "gpu usage"]),
        ("disk", ["disk", "disk space", "storage", "ssd", "free space", "drive", "hard drive"]),
        ("network", ["network", "net", "internet", "bandwidth", "speed", "network speed", "download", "upload", "wifi", "wi-fi", "wi fi", "ssid", "ethernet"]),
        ("battery", ["battery", "batt", "charge", "charging", "battery level"]),
        ("temperature", ["temp", "temperature", "temps", "heat", "thermal", "fan", "fans", "fan speed", "sensors", "cpu temp"]),
        ("weather", ["weather", "forecast", "rain", "outside"]),
        ("ip", ["ip", "ip address", "my ip", "public ip", "local ip", "what's my ip", "whats my ip", "what is my ip", "router", "ip addr"]),
    ]

    nonisolated static func metricIDs(for query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "?", with: "")
        guard q.count >= 2 else { return [] }
        return metricWords.filter { entry in
            entry.words.contains { word in word == q || (q.count >= 3 && !word.contains(" ") && word.hasPrefix(q)) }
        }.map(\.id)
    }

    func dashboardCommand() -> ModuleCommand {
        ModuleCommand(id: "dashboard", title: "System Monitor", subtitle: "Live stats for your Mac", icon: .symbol(symbol, color),
                      keywords: Self.keywords + ["dashboard", "monitor", "system", "stats"], action: monitorAction(selecting: nil))
    }

    func monitorAction(selecting kind: ModuleKind?) -> ModuleCommand.Action {
        .liveList(title: "System Monitor", placeholder: "Filter System Monitor…",
                  live: ModuleLiveList(refreshInterval: 1, initialSelection: kind?.rawValue,
                                       didAppear: { [monitor = services.monitor] in monitor.setLauncherViewing(true) },
                                       didDisappear: { [monitor = services.monitor] in monitor.setLauncherViewing(false); monitor.releaseDropdownData() })) { [weak self] in
            self?.railCommands() ?? []
        }
    }

    static let railColors: [ModuleKind: Color] = [
        .cpu: .blue, .gpu: .purple, .memory: .orange, .disk: .gray, .network: .cyan,
        .sensors: .red, .battery: .green, .time: .indigo, .weather: .teal,
    ]

    func railCommands() -> [ModuleCommand] {
        let kinds = settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        let heading = MonitorRail.heading(Health.issues(kinds: kinds, services: services))
        let services = self.services
        return kinds.map { kind in
            let entry = MonitorRail.entry(for: kind, services: services)
            return ModuleCommand(id: kind.rawValue, title: kind.title, subtitle: entry.subtitle,
                                 icon: .symbol(kind.symbol, Self.railColors[kind] ?? color), keywords: Self.keywords,
                                 action: .run { services.openActivityMonitor(); return nil })
                .accessory(entry.value)
                .extraActions([ModuleAction("Copy \(kind.title) Value", symbol: "doc.on.doc") { Pasteboard.copy(entry.value); return "Copied \(entry.value)" }])
                .section(heading)
                .detailView { AnyView(MonitorDetail(kind: kind).monitorEnvironment(services)) }
        }
    }

    var unit: TempUnit { settings.value.tempUnit }
    var bits: Bool { settings.value.network.useBits }

    func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                 keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

    public func menuItems() -> [NSMenuItem] { started ? [menuController.makeItem(title: name, symbol: symbol)] : [] }
    public func settingsView() -> AnyView? { AnyView(MonitorSettingsView().monitorEnvironment(services)) }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.location, reason: "Show local weather and the name of your Wi-Fi network.", required: false),
            ModulePermission(.calendar, reason: "List upcoming events in the dashboard’s Time section.", required: false),
            ModulePermission(.notifications, reason: "Alert you when CPU, memory, temperature, battery or disk space cross your limits.", required: false),
        ]
    }

    func menuSummary() -> String? {
        let m = services.monitor
        m.refreshLauncherIfStale()
        let parts = [
            m.launcherCPU.map { "CPU \(Fmt.percent($0.total))" },
            m.launcherMemory.flatMap { $0.total > 0 ? "Memory \(Fmt.percent($0.usage))" : nil },
            m.launcherSensors?.cpu.map { Fmt.temperature($0, unit: unit) },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum Pasteboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
