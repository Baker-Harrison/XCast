import AppKit
import SwiftUI
import XCastKit

struct MonitorRailEntry: Equatable { var value: String; var subtitle: String? }

@MainActor
enum MonitorRail {
    static func entry(for kind: ModuleKind, services: MonitorServices) -> MonitorRailEntry {
        let s = services.monitor.shadow, cfg = services.config
        switch kind {
        case .cpu: return cpu(s.cpu)
        case .gpu: return MonitorRailEntry(value: Fmt.percent(s.gpu.utilization), subtitle: s.gpu.name)
        case .memory: return memory(s.memory)
        case .disk: return disk(s.disk, volumePath: cfg.disk.volumePath)
        case .network:
            let via = s.network.primary == nil ? "Offline" : (s.network.wifi.map { $0.ssid ?? "Wi-Fi" } ?? s.network.primaryDisplayName)
            return MonitorRailEntry(value: "↓ \(Fmt.rate(s.network.inRate, bits: cfg.network.useBits))  ↑ \(Fmt.rate(s.network.outRate, bits: cfg.network.useBits))", subtitle: via)
        case .sensors:
            let t = s.sensors.cpu ?? s.sensors.gpu, word = Health.temperatureWord(t)
            let parts = [word.isEmpty ? nil : word, s.sensors.gpu.map { "GPU \(Fmt.temperature($0, unit: cfg.tempUnit))" }, s.sensors.fans.first.map { Fmt.rpm($0.rpm) }].compactMap { $0 }
            return MonitorRailEntry(value: Fmt.temperature(t, unit: cfg.tempUnit), subtitle: parts.joined(separator: " · "))
        case .battery: return battery(s.battery)
        case .time: return time(Date())
        case .weather:
            guard let c = services.weather.current else { return MonitorRailEntry(value: "—", subtitle: services.weather.hasLocation ? (services.weather.error ?? "Loading…") : "Choose a city in settings") }
            return MonitorRailEntry(value: Fmt.temperature(c.temperature, unit: cfg.tempUnit),
                                    subtitle: [services.weather.placeName.isEmpty ? nil : services.weather.placeName, WeatherCode.description(c.code)].compactMap { $0 }.joined(separator: " · "))
        }
    }

    static func cpu(_ s: CPUSample) -> MonitorRailEntry {
        MonitorRailEntry(value: Fmt.percent(s.total), subtitle: "Apps \(Fmt.percent(s.user + s.nice)) · System \(Fmt.percent(s.system)) · Load \(s.loadAverage.first.map { String(format: "%.2f", $0) } ?? "—")")
    }
    static func memory(_ s: MemorySample) -> MonitorRailEntry { MonitorRailEntry(value: Fmt.percent(s.usage), subtitle: "\(Fmt.memory(s.used)) of \(Fmt.memory(s.total)) · Pressure \(s.pressureName)") }
    static func disk(_ s: DiskSample, volumePath: String?) -> MonitorRailEntry {
        guard let v = s.volume(for: volumePath) else { return MonitorRailEntry(value: "—", subtitle: nil) }
        return MonitorRailEntry(value: "\(Fmt.bytes(v.available)) free", subtitle: "\(v.name) · \(Fmt.percent(v.usage)) of \(Fmt.bytes(v.total)) used")
    }
    static func battery(_ s: BatterySample) -> MonitorRailEntry {
        let rem = s.isCharging ? (s.timeToFull.map { "Full in \(Fmt.minutes($0))" } ?? "Plugged in") : (!s.isPluggedIn ? (s.timeToEmpty.map { "\(Fmt.minutes($0)) left" } ?? "Calculating time left…") : "Plugged in")
        return MonitorRailEntry(value: Fmt.percent(s.percent), subtitle: "\(s.stateText) · \(rem)")
    }
    static func time(_ now: Date) -> MonitorRailEntry { MonitorRailEntry(value: now.formatted(date: .omitted, time: .shortened), subtitle: now.formatted(.dateTime.weekday(.wide).month(.wide).day())) }
    static func heading(_ issues: [Health.Issue]) -> String { issues.isEmpty ? "Everything looks normal" : issues.map(\.text).joined(separator: " · ") }
}

@MainActor
extension MonitorModule {
    func metricCommands() -> [ModuleCommand] {
        let m = services.monitor, s = m.shadow
        func card(_ id: String, _ title: String, value: String, caption: String, subtitle: String?, symbol: String, keywords: [String], copy: String? = nil, expanding kind: ModuleKind?) -> ModuleCommand {
            var actions = [ModuleAction("Open Activity Monitor", symbol: "waveform.path.ecg") { [services] in services.openActivityMonitor(); return nil }]
            if let copy { actions.insert(ModuleAction("Copy \(title)", symbol: "doc.on.doc") { Pasteboard.copy(copy); return "Copied \(copy)" }, at: 0) }
            return ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords + Self.keywords, action: monitorAction(selecting: kind))
                .extraActions(actions).metric(value: value, caption: caption)
        }

        let hasCPU = !m.cpuPending && !s.cpuTotal.values.isEmpty, cpuVal = hasCPU ? Fmt.percent(s.cpu.total) : "…"
        let hasMem = s.memory.total > 0, memVal = hasMem ? Fmt.percent(s.memory.usage) : "…"
        let hasGPU = !s.gpuHistory.values.isEmpty, gpuVal = hasGPU ? Fmt.percent(s.gpu.utilization) : "…"
        let gpuSub = [s.gpu.name + (s.gpu.coreCount.map { " · \($0) cores" } ?? ""), s.gpu.memoryUsed.map { "\(Fmt.memory($0)) in use" }].compactMap { $0 }.joined(separator: " · ")
        let vol = s.disk.volume(for: services.config.disk.volumePath)
        let diskSub = vol.map { "\($0.name) · \(Fmt.percent($0.usage)) of \(Fmt.bytes($0.total)) used" + (m.diskRatesPending ? "" : " · Read \(Fmt.rate(s.disk.readRate)) · Write \(Fmt.rate(s.disk.writeRate))") }
        let hasNet = !s.netDown.values.isEmpty, n = s.network
        let netSub = !hasNet ? nil : [n.primary == nil ? "Offline" : (n.wifi.map { "Wi-Fi " + ($0.ssid.map { "“\($0)”" } ?? "(name needs Location access)") } ?? n.primaryDisplayName),
                                      n.wifi.map { "\($0.rssi) dBm, \(Fmt.signalWord($0.rssi).lowercased())" }, n.primaryInterface?.ipv4.first].compactMap { $0 }.joined(separator: " · ")
        let netVal = !hasNet || m.networkRatesPending ? "…" : "↓ \(Fmt.rate(n.inRate, bits: bits))  ↑ \(Fmt.rate(n.outRate, bits: bits))"

        var list = [
            card("cpu", "CPU Usage", value: cpuVal, caption: "CPU", subtitle: hasCPU ? "Apps \(Fmt.percent(s.cpu.user + s.cpu.nice)) · System \(Fmt.percent(s.cpu.system))" : "Measuring…",
                 symbol: ModuleKind.cpu.symbol, keywords: ["cpu", "processor", "load", "usage"], copy: hasCPU ? cpuVal : nil, expanding: .cpu),
            card("memory", "Memory Usage", value: memVal, caption: "Memory", subtitle: hasMem ? "\(Fmt.memory(s.memory.used)) of \(Fmt.memory(s.memory.total)) · \(s.memory.pressureName)" : nil,
                 symbol: ModuleKind.memory.symbol, keywords: ["memory", "ram", "swap", "pressure"], copy: hasMem ? memVal : nil, expanding: .memory),
            card("gpu", "GPU Usage", value: gpuVal, caption: "GPU", subtitle: hasGPU ? gpuSub : nil,
                 symbol: ModuleKind.gpu.symbol, keywords: ["gpu", "graphics"], copy: hasGPU ? gpuVal : nil, expanding: .gpu),
            card("disk", "Disk Space", value: vol.map { Fmt.bytes($0.available) } ?? "…", caption: "Free", subtitle: diskSub,
                 symbol: ModuleKind.disk.symbol, keywords: ["disk", "storage", "ssd", "free space", "drive", "volume"], copy: vol.map { "\(Fmt.bytes($0.available)) free" }, expanding: .disk),
            card("network", "Network Speed", value: netVal, caption: "↓ Download  ↑ Upload", subtitle: netSub,
                 symbol: ModuleKind.network.symbol, keywords: ["network", "internet", "speed", "bandwidth", "download", "upload", "wifi", "wi-fi", "ethernet"],
                 copy: hasNet && !m.networkRatesPending ? netVal : nil, expanding: .network),
        ]
        if BatteryReader.hasBattery {
            let b = s.battery, batVal = b.present ? Fmt.percent(b.percent) : "…"
            let batParts = [MonitorRail.battery(b).subtitle?.components(separatedBy: " · ").last, b.condition.map { "Condition \($0)" }, b.lowPowerMode ? "Low Power Mode" : nil].compactMap { $0 }
            list.append(card("battery", "Battery", value: batVal, caption: b.present ? b.stateText : "Battery", subtitle: b.present ? batParts.joined(separator: " · ") : nil,
                             symbol: b.present ? b.symbol : ModuleKind.battery.symbol, keywords: ["battery", "charge", "charging", "power"], copy: b.present ? batVal : nil, expanding: .battery))
        }
        let temp = s.sensors.cpu ?? s.sensors.gpu, tempVal = Fmt.temperature(temp, unit: unit)
        let tempParts = [s.sensors.gpu.map { "GPU \(Fmt.temperature($0, unit: unit))" }, s.sensors.ssd.map { "SSD \(Fmt.temperature($0, unit: unit))" },
                         s.sensors.fans.first.map { Fmt.rpm($0.rpm) }, s.sensors.systemPower.map { String(format: "%.0f W", $0) }].compactMap { $0 }
        list.append(card("temperature", "Temperature", value: tempVal, caption: temp == nil ? "CPU" : "\(s.sensors.cpu != nil ? "CPU" : "GPU") · \(Health.temperatureWord(temp))",
                         subtitle: temp == nil ? (s.sensorCPU.values.isEmpty ? "Measuring…" : "No temperature sensors found") : (tempParts.isEmpty ? nil : tempParts.joined(separator: " · ")),
                         symbol: ModuleKind.sensors.symbol, keywords: ["temperature", "temp", "heat", "thermal", "fan", "sensors"], copy: temp == nil ? nil : tempVal, expanding: .sensors))

        let w = services.weather, wWords = ["weather", "forecast", "rain", "outside"]
        if !w.hasLocation {
            list.append(ModuleCommand(id: "weather", title: "Weather", subtitle: "Choose a city in System Monitor settings", icon: .symbol(ModuleKind.weather.symbol, color),
                                      keywords: wWords + Self.keywords, action: .run { [weak self] in self?.services.openSettings(); return nil }).metric(value: "—", caption: "No location"))
        } else if let c = w.current {
            let val = Fmt.temperature(c.temperature, unit: unit), cap = WeatherCode.description(c.code)
            let parts = [w.placeName.isEmpty ? nil : w.placeName, w.daily.first.map { "High \(Fmt.temperature($0.high, unit: unit)) / Low \(Fmt.temperature($0.low, unit: unit)) · Rain \($0.precipitationChance)%" }, "Feels like \(Fmt.temperature(c.apparent, unit: unit))"].compactMap { $0 }
            list.append(card("weather", "Weather", value: val, caption: cap, subtitle: parts.joined(separator: " · "), symbol: WeatherCode.symbol(c.code, isDay: c.isDay), keywords: wWords, copy: "\(val) \(cap)", expanding: services.config.weather.enabled ? .weather : nil))
        } else {
            list.append(card("weather", "Weather", value: "…", caption: "Weather", subtitle: w.error ?? "Loading from Open-Meteo…", symbol: ModuleKind.weather.symbol, keywords: wWords, expanding: nil))
        }

        let local = n.primaryInterface?.ipv4.first, pub = m.publicIP, primaryCopy = local ?? pub
        let ipParts = [services.config.network.fetchPublicIP ? "Public \(pub ?? "…")" : nil, n.router.map { "Router \($0)" }, n.primaryDisplayName].compactMap { $0 }
        let ipExtra = [pub.map { ip in ModuleAction("Copy Public IP Address", symbol: "globe") { Pasteboard.copy(ip); return "Copied \(ip)" } },
                       local.map { ip in ModuleAction("Copy Local IP Address", symbol: "doc.on.doc") { Pasteboard.copy(ip); return "Copied \(ip)" } },
                       ModuleAction("Show Network Details", symbol: ModuleKind.network.symbol) { [weak self] in self?.showDashboard(expanding: .network); return nil }].compactMap { $0 }
        list.append(ModuleCommand(id: "ip", title: "IP Address", subtitle: ipParts.isEmpty ? nil : ipParts.joined(separator: " · "),
                                  icon: .symbol("point.3.connected.trianglepath.dotted", color), keywords: ["ip", "ip address", "my ip", "public ip", "local ip", "router", "address"] + Self.keywords,
                                  action: .run { [weak self] in guard let primaryCopy else { self?.showDashboard(expanding: .network); return nil }; Pasteboard.copy(primaryCopy); return "Copied \(primaryCopy)" })
            .extraActions(ipExtra).metric(value: local ?? (hasNet ? "Offline" : "…"), caption: local != nil ? "Local" : "IP"))
        return list
    }
}
