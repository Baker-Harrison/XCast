import AppKit
import SwiftUI
import XCastKit

typealias MonitorConfig = SettingsStore<Config>

@MainActor
final class MonitorServices: ObservableObject {
    let context: ModuleContext
    let moduleID: String
    let settings: MonitorConfig
    let dashboard: DashboardState
    let calendar = CalendarStore()
    let location = LocationProvider()
    private(set) lazy var monitor = Monitor(services: self)
    private(set) lazy var alerts = AlertManager(services: self)
    private(set) lazy var weather = WeatherStore(services: self)
    private(set) lazy var renderer = MenuBarRenderer(services: self)
    weak var presenter: DashboardPresenter?

    static let settingsKey = "monitor.config.v2"
    static let legacyDomain = "app.statline.Statline"
    static let legacyKey = "statline.config.v2"

    init(context: ModuleContext, moduleID: String) {
        self.context = context
        self.moduleID = moduleID
        settings = SettingsStore(key: Self.settingsKey, defaults: Config(), preferences: context.preferences,
                                 migrations: [.legacyDomain(Self.legacyDomain, key: Self.legacyKey)])
        dashboard = DashboardState(preferences: context.preferences)
    }

    var config: Config { settings.value }

    func openSettings() {
        presenter?.closeAll()
        context.host.openSettings(moduleID)
    }

    func openActivityMonitor() { Self.openApp("com.apple.ActivityMonitor") }

    static func openApp(_ bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    static func openURL(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}

extension View {
    @MainActor
    func monitorEnvironment(_ services: MonitorServices) -> some View {
        let monitor = services.monitor
        return environmentObject(services)
            .environmentObject(services.settings)
            .environmentObject(services.dashboard)
            .environmentObject(services.calendar)
            .environmentObject(services.weather)
            .environmentObject(services.location)
            .environmentObject(monitor.cpu)
            .environmentObject(monitor.gpu)
            .environmentObject(monitor.memory)
            .environmentObject(monitor.disk)
            .environmentObject(monitor.network)
            .environmentObject(monitor.sensors)
            .environmentObject(monitor.battery)
    }
}
