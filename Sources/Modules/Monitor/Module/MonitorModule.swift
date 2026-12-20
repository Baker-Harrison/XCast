import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class MonitorModule: XCastModule {
    public let id = "monitor", name = "System Monitor", symbol = "gauge.with.dots.needle.67percent", color = Color.green
    public let summary = "Live CPU, memory, disk, network, temperature, battery and weather stats in the menu bar, with a dashboard one click away."

    let context: ModuleContext, services: MonitorServices, menuController = MenuController()
    private var started = false, labelShown = false, cancellables = Set<AnyCancellable>()
    var settings: MonitorConfig { services.settings }
    var unit: TempUnit { services.config.tempUnit }
    var bits: Bool { services.config.network.useBits }
    var isStatusItemVisible: Bool { services.config.statusItem }
    func setStatusItemVisible(_ visible: Bool) { services.config.statusItem = visible }
    static let keywords = ["statline", "istat", "istat menus", "system monitor", "stats", "activity", "performance"]

    public init(context: ModuleContext) { self.context = context; services = MonitorServices(context: context, moduleID: "monitor") }

    public func start() {
        guard !started else { return }; started = true; menuController.module = self
        services.monitor.start(); services.alerts.start(); services.weather.start(); syncStatusItem(services.config.statusItem)
        settings.$value.map(\.statusItem).removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] in self?.syncStatusItem($0) }.store(in: &cancellables)
    }

    public func stop() {
        guard started else { return }; started = false; cancellables.removeAll(); syncStatusItem(false)
        services.monitor.stop(); services.alerts.stop(); services.weather.stop(); services.calendar.stop(); menuController.module = nil
    }

    private func syncStatusItem(_ visible: Bool) {
        guard visible != labelShown else { return }; labelShown = visible
        if visible { services.renderer.attach(); services.monitor.labelBecameVisible() } else { services.renderer.detach() }
    }

    public func releaseMemory() { services.monitor.releaseLauncherCache(); services.monitor.releaseDropdownData() }
    func showDashboard(expanding kind: ModuleKind? = nil) { if let kind { services.selectedKind = kind }; context.host.openWorkspace(id) }

    public func livePills() -> [ModuleLivePill] {
        let kinds = services.config.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        guard let first = Health.issues(kinds: kinds, services: services).first else { return [] }
        return [ModuleLivePill(id: "monitor-alert-\(first.kind.rawValue)", moduleID: id, title: first.kind.title, subtitle: first.text,
                               symbol: first.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                               tint: first.status.color, priority: 55, openAction: { [weak self] in self?.showDashboard(expanding: first.kind) })]
    }

    public func workspace() -> ModuleWorkspace? {
        ModuleWorkspace(id: id, title: "System Monitor", symbol: symbol, tint: XCastAccent.monitor,
                        subtitle: "Live CPU, GPU, memory, disk, network, sensors, battery and weather",
                        makeView: { [services] in AnyView(MonitorWorkspaceView(services: services)) })
    }

    public func commands() -> [ModuleCommand] {
        services.monitor.refreshLauncherIfStale(); let visible = isStatusItemVisible
        return [
            ModuleCommand(id: "dashboard", title: "System Monitor", subtitle: "Live stats for your Mac", icon: .symbol(symbol, color),
                          keywords: Self.keywords + ["dashboard", "monitor", "system", "stats"], action: monitorAction(selecting: nil)),
        ] + metricCommands() + [
            processesCommand(byMemory: false), processesCommand(byMemory: true),
            command("menu-bar", visible ? "Hide System Monitor Stats from Menu Bar" : "Show System Monitor Stats in Menu Bar",
                    symbol: "menubar.rectangle", keywords: Self.keywords + ["menu bar", "status item", "toggle"]) { [weak self] in
                self?.setStatusItemVisible(!visible); return visible ? "System Monitor is still in XCast’s menu" : "System Monitor stats are in the menu bar"
            },
            command("settings", "System Monitor Settings", symbol: "gearshape.fill", keywords: Self.keywords + ["preferences", "options", "alerts", "notifications"]) { [weak self] in
                self?.services.openSettings(); return nil
            },
        ]
    }

    public func results(for query: String) -> [ModuleCommand] {
        let ids = Self.metricIDs(for: query); guard !ids.isEmpty else { return [] }
        services.monitor.refreshLauncherIfStale(); if ids.contains("weather") { services.monitor.refreshWeatherIfStale() }
        let all = metricCommands(); return ids.compactMap { id in all.first { $0.id == id } }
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
        return metricWords.filter { $0.words.contains { $0 == q || (q.count >= 3 && !$0.contains(" ") && $0.hasPrefix(q)) } }.map(\.id)
    }

    func monitorAction(selecting kind: ModuleKind?) -> ModuleCommand.Action {
        .liveList(title: "System Monitor", placeholder: "Filter System Monitor…",
                  live: ModuleLiveList(refreshInterval: 1, initialSelection: kind?.rawValue,
                                       didAppear: { [monitor = services.monitor] in monitor.setLauncherViewing(true) },
                                       didDisappear: { [monitor = services.monitor] in monitor.setLauncherViewing(false); monitor.releaseDropdownData() })) { [weak self] in
            self?.railCommands() ?? []
        }
    }

    func railCommands() -> [ModuleCommand] {
        let colors: [ModuleKind: Color] = [.cpu: .blue, .gpu: .purple, .memory: .orange, .disk: .gray, .network: .cyan, .sensors: .red, .battery: .green, .time: .indigo, .weather: .teal]
        let kinds = services.config.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
        let heading = MonitorRail.heading(Health.issues(kinds: kinds, services: services))
        return kinds.map { kind in
            let entry = MonitorRail.entry(for: kind, services: services)
            var cmd = ModuleCommand(id: kind.rawValue, title: kind.title, subtitle: entry.subtitle, icon: .symbol(kind.symbol, colors[kind] ?? color),
                                    keywords: Self.keywords, action: .run { [services] in services.openActivityMonitor(); return nil })
                .accessory(entry.value).section(heading)
                .extraActions([ModuleAction("Copy \(kind.title) Value", symbol: "doc.on.doc") { Pasteboard.copy(entry.value); return "Copied \(entry.value)" }])
            cmd.detail = .view { [services] in AnyView(MonitorDetail(kind: kind).environment(services)) }
            return cmd
        }
    }

    private func processesCommand(byMemory: Bool) -> ModuleCommand {
        let title = byMemory ? "Top Processes by Memory" : "Top Processes"
        return ModuleCommand(id: byMemory ? "processes-memory" : "processes", title: title, subtitle: byMemory ? "Using the most memory" : "Using the most CPU",
                             icon: .symbol(byMemory ? "memorychip" : "list.number", color),
                             keywords: ["processes", "top", "apps", "kill", "quit", "task manager", "activity monitor", byMemory ? "memory" : "cpu", byMemory ? "ram" : "usage"] + Self.keywords,
                             action: .liveList(title: title, placeholder: "Search processes…", live: ModuleLiveList(refreshInterval: 2, didAppear: {}, didDisappear: {})) { [weak self] in
            self?.services.monitor.cachedTopProcesses().sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(40).map { row in
                let app = NSRunningApplication(processIdentifier: row.pid), cpu = String(format: "%.1f%%", row.cpu), mem = Fmt.memory(row.memory)
                let path = app?.bundleURL?.path ?? ProcessReader.executablePath(row.pid)
                return ModuleCommand(id: "proc-\(row.pid)", title: row.name, subtitle: byMemory ? "\(mem) · \(cpu) CPU" : "\(cpu) CPU · \(mem)",
                                     icon: .fileIcon(app?.bundleURL?.path, fallback: "gearshape", .gray), keywords: ["\(row.pid)"],
                                     action: .run { [services = self?.services] in
                                         if let app = NSRunningApplication(processIdentifier: row.pid), app.activationPolicy == .regular { app.activate() }
                                         else { services?.openActivityMonitor() }
                                         return nil
                                     })
                    .accessory(byMemory ? mem : cpu).detail("PID \(row.pid)\nCPU \(cpu)\nMemory \(mem)" + (path.map { "\n\n\($0)" } ?? ""))
                    .extraActions([
                        ModuleAction("Quit Process", symbol: "xmark.circle") { Self.quit(pid: row.pid, name: row.name, force: false) },
                        ModuleAction("Force Quit Process", symbol: "xmark.octagon") { Self.quit(pid: row.pid, name: row.name, force: true) },
                        ModuleAction("Copy Process ID", symbol: "number") { Pasteboard.copy("\(row.pid)"); return "Copied \(row.pid)" },
                    ])
            } ?? []
        })
    }

    nonisolated static func quit(pid: pid_t, name: String, force: Bool) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited, force ? app.forceTerminate() : app.terminate() { return force ? "Force quit \(name)" : "Quit \(name)" }
        if kill(pid, force ? SIGKILL : SIGTERM) == 0 { return force ? "Force quit \(name)" : "Quit \(name)" }
        return errno == EPERM ? "\(name) belongs to another user" : "Couldn’t quit \(name)"
    }

    public func menuItems() -> [NSMenuItem] { started ? [submenu(delegate: menuController, configure: menuController.menuNeedsUpdate)] : [] }
    public func settingsView() -> AnyView? { AnyView(MonitorSettingsView().environment(services)) }
    public var permissions: [ModulePermission] {
        [ModulePermission(.location, reason: "Show local weather and the name of your Wi-Fi network.", required: false),
         ModulePermission(.calendar, reason: "List upcoming events in the dashboard’s Time section.", required: false),
         ModulePermission(.notifications, reason: "Alert you when CPU, memory, temperature, battery or disk space cross your limits.", required: false)]
    }

    func menuSummary() -> String? {
        services.monitor.refreshLauncherIfStale(); let s = services.monitor.shadow
        let parts = [s.cpuTotal.values.isEmpty ? nil : "CPU \(Fmt.percent(s.cpu.total))",
                     s.memory.total > 0 ? "Memory \(Fmt.percent(s.memory.usage))" : nil,
                     s.sensors.cpu.map { Fmt.temperature($0, unit: unit) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum Pasteboard { static func copy(_ string: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(string, forType: .string) } }
