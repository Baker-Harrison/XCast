import AppKit
import Combine
import Observation
import XCastKit

typealias MonitorConfig = SettingsStore<Config>

@Observable
@MainActor
final class MonitorServices {
    let context: ModuleContext; let moduleID: String; let settings: MonitorConfig
    var config: Config { didSet { if settings.value != config { settings.value = config } } }
    let calendar = CalendarStore(); let location = LocationProvider()
    @ObservationIgnored private(set) lazy var monitor = Monitor(services: self)
    @ObservationIgnored private(set) lazy var alerts = AlertManager(services: self)
    @ObservationIgnored private(set) lazy var weather = WeatherStore(services: self)
    @ObservationIgnored private(set) lazy var renderer = MenuBarRenderer(services: self)
    var selectedKind: ModuleKind = .cpu
    @ObservationIgnored private var configSink: AnyCancellable?

    init(context: ModuleContext, moduleID: String) {
        self.context = context; self.moduleID = moduleID
        let store = SettingsStore(key: "monitor.config.v2", defaults: Config(), preferences: context.preferences,
                                  migrations: [.legacyDomain("app.statline.Statline", key: "statline.config.v2")])
        self.settings = store; self.config = store.value
        configSink = store.changes.sink { [weak self] change in if self?.config != change.new { self?.config = change.new } }
    }

    func openSettings() { context.host.openSettings(moduleID) }
    func openActivityMonitor() { Self.openApp("com.apple.ActivityMonitor") }
    static func openApp(_ bundleID: String) { if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) } }
    static func openURL(_ string: String) { if let url = URL(string: string) { NSWorkspace.shared.open(url) } }
}
