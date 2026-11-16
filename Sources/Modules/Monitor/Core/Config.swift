import Foundation
import Combine

enum ModuleKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cpu, gpu, memory, disk, network, sensors, battery, time, weather

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        case .disk: return "Disks"
        case .network: return "Network"
        case .sensors: return "Sensors"
        case .battery: return "Battery"
        case .time: return "Time"
        case .weather: return "Weather"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "cube.transparent"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network: return "network"
        case .sensors: return "thermometer.medium"
        case .battery: return "battery.75percent"
        case .time: return "clock"
        case .weather: return "cloud.sun"
        }
    }
}

enum TempUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var label: String { self == .celsius ? "Celsius (°C)" : "Fahrenheit (°F)" }
}

/// A single value that can be shown in the (one) menu bar item.
enum MenuMetric: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cpu, gpu, memory, disk, network, cpuTemp, gpuTemp, fan, power, battery, time, weather

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU usage"
        case .gpu: return "GPU usage"
        case .memory: return "Memory usage"
        case .disk: return "Disk usage"
        case .network: return "Network up/down"
        case .cpuTemp: return "CPU temperature"
        case .gpuTemp: return "GPU temperature"
        case .fan: return "Fan speed"
        case .power: return "System power"
        case .battery: return "Battery"
        case .time: return "Clock"
        case .weather: return "Weather"
        }
    }

    /// Tiny caption shown above the value in the stacked style.
    var caption: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "MEM"
        case .disk: return "SSD"
        case .network: return "NET"
        case .cpuTemp: return "CPU°"
        case .gpuTemp: return "GPU°"
        case .fan: return "FAN"
        case .power: return "PWR"
        case .battery: return "BAT"
        case .time: return ""
        case .weather: return ""
        }
    }

    /// The module whose data this metric needs.
    var module: ModuleKind {
        switch self {
        case .cpu: return .cpu
        case .gpu: return .gpu
        case .memory: return .memory
        case .disk: return .disk
        case .network: return .network
        case .cpuTemp, .gpuTemp, .fan, .power: return .sensors
        case .battery: return .battery
        case .time: return .time
        case .weather: return .weather
        }
    }
}

enum MenuBarStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case stacked, inline
    var id: String { rawValue }
    var label: String { self == .stacked ? "Compact (caption above value)" : "Inline (single line)" }
}

struct MenuBarConfig: Codable, Equatable, Sendable {
    var showIcon = true
    var style: MenuBarStyle = .stacked
    var metrics: [MenuMetric] = [.cpu, .memory]
}

struct DiskConfig: Codable, Equatable, Sendable {
    var enabled = true
    /// Mount path of the volume summarised in the overview / menu bar; nil = startup disk.
    var volumePath: String? = nil
}

struct NetworkConfig: Codable, Equatable, Sendable {
    var enabled = true
    var useBits = false
    var fetchPublicIP = true
    var pingHost = "1.1.1.1"
}

struct TimeConfig: Codable, Equatable, Sendable {
    var enabled = true
    var format = "EEE h:mm a"
    var worldClocks: [String] = ["America/Los_Angeles", "Europe/London", "Asia/Tokyo"]
    var showEvents = false
}

struct WeatherLocation: Codable, Equatable, Hashable, Identifiable, Sendable {
    var name: String
    var region: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(latitude),\(longitude)" }
    var displayName: String { region.isEmpty ? name : "\(name), \(region)" }
}

struct WeatherConfig: Codable, Equatable, Sendable {
    var enabled = false
    var useCurrentLocation = false
    var location: WeatherLocation? = nil
}

/// Simple on/off for modules without extra options.
struct ModuleToggle: Codable, Equatable, Sendable {
    var enabled: Bool
}

struct AlertsConfig: Codable, Equatable, Sendable {
    var cpuEnabled = false
    var cpuThreshold = 90.0
    var memoryEnabled = false
    var memoryThreshold = 90.0
    var tempEnabled = false
    var tempThreshold = 95.0
    var batteryLowEnabled = true
    var batteryLowThreshold = 15.0
    var batteryFullEnabled = false
    var diskEnabled = false
    var diskFreeThresholdGB = 10.0
}

struct Config: Codable, Equatable, Sendable {
    var interval: Double = 2
    var tempUnit: TempUnit = Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    var order: [ModuleKind] = ModuleKind.allCases
    var menuBar = MenuBarConfig()
    var cpu = ModuleToggle(enabled: true)
    var gpu = ModuleToggle(enabled: true)
    var memory = ModuleToggle(enabled: true)
    var disk = DiskConfig()
    var network = NetworkConfig()
    var sensors = ModuleToggle(enabled: true)
    var battery = ModuleToggle(enabled: true)
    var time = TimeConfig()
    var weather = WeatherConfig()
    var alerts = AlertsConfig()
    /// Whether System Monitor keeps its own item in the menu bar (the dashboard is also
    /// reachable from XCast's menu and the launcher).
    var statusItem = true

    func isEnabled(_ kind: ModuleKind) -> Bool {
        switch kind {
        case .cpu: return cpu.enabled
        case .gpu: return gpu.enabled
        case .memory: return memory.enabled
        case .disk: return disk.enabled
        case .network: return network.enabled
        case .sensors: return sensors.enabled
        case .battery: return battery.enabled && BatteryReader.hasBattery
        case .time: return time.enabled
        case .weather: return weather.enabled
        }
    }

    func setEnabled(_ kind: ModuleKind, _ on: Bool) -> Config {
        var c = self
        switch kind {
        case .cpu: c.cpu.enabled = on
        case .gpu: c.gpu.enabled = on
        case .memory: c.memory.enabled = on
        case .disk: c.disk.enabled = on
        case .network: c.network.enabled = on
        case .sensors: c.sensors.enabled = on
        case .battery: c.battery.enabled = on
        case .time: c.time.enabled = on
        case .weather: c.weather.enabled = on
        }
        return c
    }

    /// Every module in the user's order (unknown/new ones appended).
    var orderedModules: [ModuleKind] {
        var seen = Set<ModuleKind>()
        return (order + ModuleKind.allCases).filter { seen.insert($0).inserted }
    }

    /// Ordered list of modules shown as sections of the dropdown.
    var enabledModules: [ModuleKind] { orderedModules.filter { isEnabled($0) } }

    /// Modules whose data must be sampled: dropdown sections plus anything the menu bar shows.
    var sampledModules: Set<ModuleKind> {
        Set(enabledModules).union(menuBar.metrics.map(\.module))
    }
}

// Tolerant decoding: a corrupt or outdated section falls back to its defaults
// instead of wiping every setting.
extension Config {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        interval = get(.interval, interval)
        tempUnit = get(.tempUnit, tempUnit)
        order = get(.order, order)
        menuBar = get(.menuBar, menuBar)
        cpu = get(.cpu, cpu)
        gpu = get(.gpu, gpu)
        memory = get(.memory, memory)
        disk = get(.disk, disk)
        network = get(.network, network)
        sensors = get(.sensors, sensors)
        battery = get(.battery, battery)
        time = get(.time, time)
        weather = get(.weather, weather)
        alerts = get(.alerts, alerts)
        statusItem = get(.statusItem, statusItem)
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static let key = "monitor.config.v2"
    /// Where the standalone menu bar app kept its settings, read once on first run.
    static let legacyDomain = "app.statline.Statline"
    private static let legacyKey = "statline.config.v2"

    @Published var config: Config {
        didSet { if config != oldValue { save() } }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            config = decoded
        } else if let data = UserDefaults(suiteName: Self.legacyDomain)?.data(forKey: Self.legacyKey),
                  let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            config = decoded
            save()
        } else {
            config = Config()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    func reset() { config = Config() }
}
