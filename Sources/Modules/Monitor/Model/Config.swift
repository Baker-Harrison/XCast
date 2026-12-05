import XCastKit
import Foundation

enum ModuleKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cpu, gpu, memory, disk, network, sensors, battery, time, weather
    var id: String { rawValue }
    var title: String { meta.0 }
    var symbol: String { meta.1 }

    private var meta: (String, String) {
        switch self {
        case .cpu: ("CPU", "cpu")
        case .gpu: ("GPU", "cube.transparent")
        case .memory: ("Memory", "memorychip")
        case .disk: ("Disks", "internaldrive")
        case .network: ("Network", "network")
        case .sensors: ("Sensors", "thermometer.medium")
        case .battery: ("Battery", "battery.75percent")
        case .time: ("Time", "clock")
        case .weather: ("Weather", "cloud.sun")
        }
    }
}

enum TempUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var label: String { self == .celsius ? "Celsius (°C)" : "Fahrenheit (°F)" }
}

enum MenuMetric: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cpu, gpu, memory, disk, network, cpuTemp, gpuTemp, fan, power, battery, time, weather
    var id: String { rawValue }
    var title: String { meta.0 }
    var caption: String { meta.1 }
    var module: ModuleKind { meta.2 }

    private var meta: (String, String, ModuleKind) {
        switch self {
        case .cpu: ("CPU usage", "CPU", .cpu)
        case .gpu: ("GPU usage", "GPU", .gpu)
        case .memory: ("Memory usage", "MEM", .memory)
        case .disk: ("Disk usage", "SSD", .disk)
        case .network: ("Network up/down", "NET", .network)
        case .cpuTemp: ("CPU temperature", "CPU°", .sensors)
        case .gpuTemp: ("GPU temperature", "GPU°", .sensors)
        case .fan: ("Fan speed", "FAN", .sensors)
        case .power: ("System power", "PWR", .sensors)
        case .battery: ("Battery", "BAT", .battery)
        case .time: ("Clock", "", .time)
        case .weather: ("Weather", "", .weather)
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
    var name: String, region: String, latitude: Double, longitude: Double
    var id: String { "\(latitude),\(longitude)" }
    var displayName: String { region.isEmpty ? name : "\(name), \(region)" }
}

struct WeatherConfig: Codable, Equatable, Sendable {
    var enabled = false
    var useCurrentLocation = false
    var location: WeatherLocation? = nil
}

struct ModuleToggle: Codable, Equatable, Sendable { var enabled: Bool }

struct AlertsConfig: Codable, Equatable, Sendable {
    var cpuEnabled = false, cpuThreshold = 90.0
    var memoryEnabled = false, memoryThreshold = 90.0
    var tempEnabled = false, tempThreshold = 95.0
    var batteryLowEnabled = true, batteryLowThreshold = 15.0
    var batteryFullEnabled = false
    var diskEnabled = false, diskFreeThresholdGB = 10.0
}

struct Config: Codable, Equatable, Sendable {
    var interval: Double = 2
    var tempUnit: TempUnit = Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    var order: [ModuleKind] = ModuleKind.allCases
    var menuBar = MenuBarConfig()
    var cpu = ModuleToggle(enabled: true), gpu = ModuleToggle(enabled: true), memory = ModuleToggle(enabled: true)
    var disk = DiskConfig(), network = NetworkConfig()
    var sensors = ModuleToggle(enabled: true), battery = ModuleToggle(enabled: true)
    var time = TimeConfig(), weather = WeatherConfig(), alerts = AlertsConfig()
    var statusItem = true

    private static func togglePath(for kind: ModuleKind) -> WritableKeyPath<Config, Bool> {
        switch kind {
        case .cpu: return \.cpu.enabled
        case .gpu: return \.gpu.enabled
        case .memory: return \.memory.enabled
        case .disk: return \.disk.enabled
        case .network: return \.network.enabled
        case .sensors: return \.sensors.enabled
        case .battery: return \.battery.enabled
        case .time: return \.time.enabled
        case .weather: return \.weather.enabled
        }
    }

    func isEnabled(_ kind: ModuleKind) -> Bool {
        let on = self[keyPath: Self.togglePath(for: kind)]
        return kind == .battery ? on && BatteryReader.hasBattery : on
    }

    func setEnabled(_ kind: ModuleKind, _ on: Bool) -> Config {
        var c = self
        c[keyPath: Self.togglePath(for: kind)] = on
        return c
    }

    var orderedModules: [ModuleKind] {
        var seen = Set<ModuleKind>()
        return (order + ModuleKind.allCases).filter { seen.insert($0).inserted }
    }

    var enabledModules: [ModuleKind] { orderedModules.filter { isEnabled($0) } }

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? d }
        interval = get(.interval, interval); tempUnit = get(.tempUnit, tempUnit); order = get(.order, order)
        menuBar = get(.menuBar, menuBar); cpu = get(.cpu, cpu); gpu = get(.gpu, gpu); memory = get(.memory, memory)
        disk = get(.disk, disk); network = get(.network, network); sensors = get(.sensors, sensors)
        battery = get(.battery, battery); time = get(.time, time); weather = get(.weather, weather)
        alerts = get(.alerts, alerts); statusItem = get(.statusItem, statusItem)
    }
}
