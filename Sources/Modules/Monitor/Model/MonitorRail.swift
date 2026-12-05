import Foundation

struct MonitorRailEntry: Equatable {
    var value: String
    var subtitle: String?
}

@MainActor
enum MonitorRail {
    static func entry(for kind: ModuleKind, services: MonitorServices) -> MonitorRailEntry {
        let m = services.monitor
        let cfg = services.config
        switch kind {
        case .cpu: return cpu(m.cpu.sample)
        case .gpu: return gpu(m.gpu.sample)
        case .memory: return memory(m.memory.sample)
        case .disk: return disk(m.disk.sample, volumePath: cfg.disk.volumePath)
        case .network: return network(m.network.sample, bits: cfg.network.useBits)
        case .sensors: return sensors(m.sensors.sample, unit: cfg.tempUnit)
        case .battery: return battery(m.battery.sample)
        case .time: return time(Date())
        case .weather: return weather(services.weather, unit: cfg.tempUnit)
        }
    }

    static func cpu(_ s: CPUSample) -> MonitorRailEntry {
        let load = s.loadAverage.first.map { String(format: "%.2f", $0) } ?? "—"
        return MonitorRailEntry(value: Fmt.percent(s.total),
                                subtitle: "Apps \(Fmt.percent(s.user + s.nice)) · System \(Fmt.percent(s.system)) · Load \(load)")
    }

    static func memory(_ s: MemorySample) -> MonitorRailEntry {
        MonitorRailEntry(value: Fmt.percent(s.usage),
                         subtitle: "\(Fmt.memory(s.used)) of \(Fmt.memory(s.total)) · Pressure \(s.pressureName)")
    }

    static func gpu(_ s: GPUSample) -> MonitorRailEntry {
        MonitorRailEntry(value: Fmt.percent(s.utilization), subtitle: s.name)
    }

    static func disk(_ s: DiskSample, volumePath: String?) -> MonitorRailEntry {
        guard let volume = s.volume(for: volumePath) else { return MonitorRailEntry(value: "—", subtitle: nil) }
        return MonitorRailEntry(value: "\(Fmt.bytes(volume.available)) free",
                                subtitle: "\(volume.name) · \(Fmt.percent(volume.usage)) of \(Fmt.bytes(volume.total)) used")
    }

    static func network(_ s: NetworkSample, bits: Bool) -> MonitorRailEntry {
        let via = s.primary == nil ? "Offline" : (s.wifi.map { $0.ssid ?? "Wi-Fi" } ?? s.primaryDisplayName)
        return MonitorRailEntry(value: "↓ \(Fmt.rate(s.inRate, bits: bits))  ↑ \(Fmt.rate(s.outRate, bits: bits))", subtitle: via)
    }

    static func sensors(_ s: SensorsSample, unit: TempUnit) -> MonitorRailEntry {
        var parts: [String] = []
        if let gpu = s.gpu { parts.append("GPU \(Fmt.temperature(gpu, unit: unit))") }
        if let fan = s.fans.first { parts.append(Fmt.rpm(fan.rpm)) }
        let temperature = s.cpu ?? s.gpu
        let word = Health.temperatureWord(temperature)
        return MonitorRailEntry(value: Fmt.temperature(temperature, unit: unit),
                                subtitle: ([word.isEmpty ? nil : word] + parts).compactMap { $0 }.joined(separator: " · "))
    }

    static func battery(_ s: BatterySample) -> MonitorRailEntry {
        let remaining: String
        if s.isCharging, let t = s.timeToFull {
            remaining = "Full in \(Fmt.minutes(t))"
        } else if !s.isPluggedIn {
            remaining = s.timeToEmpty.map { "\(Fmt.minutes($0)) left" } ?? "Calculating time left…"
        } else {
            remaining = "Plugged in"
        }
        return MonitorRailEntry(value: Fmt.percent(s.percent), subtitle: "\(s.stateText) · \(remaining)")
    }

    static func time(_ now: Date) -> MonitorRailEntry {
        MonitorRailEntry(value: now.formatted(date: .omitted, time: .shortened),
                         subtitle: now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
    }

    static func weather(_ store: WeatherStore, unit: TempUnit) -> MonitorRailEntry {
        guard let current = store.current else {
            return MonitorRailEntry(value: "—", subtitle: store.hasLocation ? (store.error ?? "Loading…") : "Choose a city in settings")
        }
        let place = store.placeName.isEmpty ? nil : store.placeName
        return MonitorRailEntry(value: Fmt.temperature(current.temperature, unit: unit),
                                subtitle: [place, WeatherCode.description(current.code)].compactMap { $0 }.joined(separator: " · "))
    }

    static func heading(_ issues: [Health.Issue]) -> String {
        issues.isEmpty ? "Everything looks normal" : issues.map(\.text).joined(separator: " · ")
    }
}
