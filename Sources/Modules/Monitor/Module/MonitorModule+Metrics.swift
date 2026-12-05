import AppKit
import SwiftUI
import XCastKit

@MainActor
extension MonitorModule {
    func metricCommands() -> [ModuleCommand] {
        var list = [cpuMetric(), memoryMetric(), gpuMetric(), diskMetric(), networkMetric()]
        if BatteryReader.hasBattery { list.append(batteryMetric()) }
        return list + [temperatureMetric(), weatherMetric(), ipMetric()]
    }

    func metric(_ id: String, _ title: String, value: String, caption: String, subtitle: String?,
                symbol: String, keywords: [String], copy: String? = nil, expanding kind: ModuleKind?,
                extra: [ModuleAction] = []) -> ModuleCommand {
        var actions = extra
        if let copy { actions.insert(ModuleAction("Copy \(title)", symbol: "doc.on.doc") { Pasteboard.copy(copy); return "Copied \(copy)" }, at: 0) }
        actions.append(ModuleAction("Open Activity Monitor", symbol: "waveform.path.ecg") { [services] in services.openActivityMonitor(); return nil })
        return ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color),
                             keywords: keywords + Self.keywords, action: monitorAction(selecting: kind))
            .extraActions(actions)
            .metric(value: value, caption: caption)
    }

    private func cpuMetric() -> ModuleCommand {
        let words = ["cpu", "processor", "load", "usage"]
        guard let c = services.monitor.launcherCPU else {
            return metric("cpu", "CPU Usage", value: "…", caption: "CPU", subtitle: "Measuring…", symbol: ModuleKind.cpu.symbol, keywords: words, expanding: .cpu)
        }
        let val = Fmt.percent(c.total)
        return metric("cpu", "CPU Usage", value: val, caption: "CPU", subtitle: "Apps \(Fmt.percent(c.user + c.nice)) · System \(Fmt.percent(c.system))",
                      symbol: ModuleKind.cpu.symbol, keywords: words, copy: val, expanding: .cpu)
    }

    private func memoryMetric() -> ModuleCommand {
        let words = ["memory", "ram", "swap", "pressure"]
        guard let m = services.monitor.launcherMemory, m.total > 0 else {
            return metric("memory", "Memory Usage", value: "…", caption: "Memory", subtitle: nil, symbol: ModuleKind.memory.symbol, keywords: words, expanding: .memory)
        }
        let val = Fmt.percent(m.usage)
        return metric("memory", "Memory Usage", value: val, caption: "Memory", subtitle: "\(Fmt.memory(m.used)) of \(Fmt.memory(m.total)) · \(m.pressureName)",
                      symbol: ModuleKind.memory.symbol, keywords: words, copy: val, expanding: .memory)
    }

    private func gpuMetric() -> ModuleCommand {
        let words = ["gpu", "graphics"]
        guard let g = services.monitor.launcherGPU else {
            return metric("gpu", "GPU Usage", value: "…", caption: "GPU", subtitle: nil, symbol: ModuleKind.gpu.symbol, keywords: words, expanding: .gpu)
        }
        let parts = [g.name + (g.coreCount.map { " · \($0) cores" } ?? ""), g.memoryUsed.map { "\(Fmt.memory($0)) in use" }].compactMap { $0 }
        let val = Fmt.percent(g.utilization)
        return metric("gpu", "GPU Usage", value: val, caption: "GPU", subtitle: parts.joined(separator: " · "),
                      symbol: ModuleKind.gpu.symbol, keywords: words, copy: val, expanding: .gpu)
    }

    private func diskMetric() -> ModuleCommand {
        let words = ["disk", "storage", "ssd", "free space", "drive", "volume"]
        let monitor = services.monitor
        guard let d = monitor.launcherDisk, let v = d.volume(for: settings.value.disk.volumePath) else {
            return metric("disk", "Disk Space", value: "…", caption: "Free", subtitle: nil, symbol: ModuleKind.disk.symbol, keywords: words, expanding: .disk)
        }
        var subtitle = "\(v.name) · \(Fmt.percent(v.usage)) of \(Fmt.bytes(v.total)) used"
        if !monitor.diskRatesPending { subtitle += " · Read \(Fmt.rate(d.readRate)) · Write \(Fmt.rate(d.writeRate))" }
        return metric("disk", "Disk Space", value: Fmt.bytes(v.available), caption: "Free", subtitle: subtitle,
                      symbol: ModuleKind.disk.symbol, keywords: words, copy: "\(Fmt.bytes(v.available)) free", expanding: .disk)
    }

    private func networkMetric() -> ModuleCommand {
        let words = ["network", "internet", "speed", "bandwidth", "download", "upload", "wifi", "wi-fi", "ethernet"]
        let monitor = services.monitor
        guard let n = monitor.launcherNetwork else {
            return metric("network", "Network Speed", value: "…", caption: "↓ Download  ↑ Upload", subtitle: nil, symbol: ModuleKind.network.symbol, keywords: words, expanding: .network)
        }
        var parts: [String] = []
        if n.primary == nil { parts.append("Offline") }
        else if let w = n.wifi {
            parts.append("Wi-Fi " + (w.ssid.map { "“\($0)”" } ?? "(name needs Location access)"))
            parts.append("\(w.rssi) dBm, \(Fmt.signalWord(w.rssi).lowercased())")
        } else if let name = n.primaryDisplayName { parts.append(name) }
        if let ip = n.primaryInterface?.ipv4.first { parts.append(ip) }
        let pending = monitor.networkRatesPending
        let value = pending ? "…" : "↓ \(Fmt.rate(n.inRate, bits: bits))  ↑ \(Fmt.rate(n.outRate, bits: bits))"
        return metric("network", "Network Speed", value: value, caption: "↓ Download  ↑ Upload", subtitle: parts.joined(separator: " · "),
                      symbol: ModuleKind.network.symbol, keywords: words, copy: pending ? nil : value, expanding: .network)
    }

    private func batteryMetric() -> ModuleCommand {
        let words = ["battery", "charge", "charging", "power"]
        guard let b = services.monitor.launcherBattery, b.present else {
            return metric("battery", "Battery", value: "…", caption: "Battery", subtitle: nil, symbol: ModuleKind.battery.symbol, keywords: words, expanding: .battery)
        }
        let parts = [
            MonitorRail.battery(b).subtitle?.components(separatedBy: " · ").last,
            b.condition.map { "Condition \($0)" },
            b.lowPowerMode ? "Low Power Mode" : nil,
        ].compactMap { $0 }
        let val = Fmt.percent(b.percent)
        return metric("battery", "Battery", value: val, caption: b.stateText, subtitle: parts.joined(separator: " · "),
                      symbol: b.symbol, keywords: words, copy: val, expanding: .battery)
    }

    private func temperatureMetric() -> ModuleCommand {
        let words = ["temperature", "temp", "heat", "thermal", "fan", "sensors"]
        guard let s = services.monitor.launcherSensors, s.cpu != nil || s.gpu != nil else {
            return metric("temperature", "Temperature", value: "—", caption: "CPU",
                          subtitle: services.monitor.launcherSensors == nil ? "Measuring…" : "No temperature sensors found",
                          symbol: ModuleKind.sensors.symbol, keywords: words, expanding: .sensors)
        }
        let parts = [
            s.gpu.map { "GPU \(Fmt.temperature($0, unit: unit))" },
            s.ssd.map { "SSD \(Fmt.temperature($0, unit: unit))" },
            s.fans.first.map { Fmt.rpm($0.rpm) },
            s.systemPower.map { String(format: "%.0f W", $0) },
        ].compactMap { $0 }
        let value = Fmt.temperature(s.cpu ?? s.gpu, unit: unit)
        let word = Health.temperatureWord(s.cpu ?? s.gpu)
        return metric("temperature", "Temperature", value: value, caption: s.cpu != nil ? "CPU · \(word)" : "GPU · \(word)",
                      subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "), symbol: ModuleKind.sensors.symbol,
                      keywords: words, copy: value, expanding: .sensors)
    }

    private func weatherMetric() -> ModuleCommand {
        let words = ["weather", "forecast", "rain", "outside"]
        let store = services.weather
        guard store.hasLocation else {
            return ModuleCommand(id: "weather", title: "Weather", subtitle: "Choose a city in System Monitor settings",
                                 icon: .symbol(ModuleKind.weather.symbol, color), keywords: words + Self.keywords,
                                 action: .run { [weak self] in self?.services.openSettings(); return nil })
                .metric(value: "—", caption: "No location")
        }
        guard let c = store.current else {
            return metric("weather", "Weather", value: "…", caption: "Weather", subtitle: store.error ?? "Loading from Open-Meteo…",
                          symbol: ModuleKind.weather.symbol, keywords: words, expanding: nil)
        }
        let parts = [
            store.placeName.isEmpty ? nil : store.placeName,
            store.daily.first.map { "High \(Fmt.temperature($0.high, unit: unit)) / Low \(Fmt.temperature($0.low, unit: unit)) · Rain \($0.precipitationChance)%" },
            "Feels like \(Fmt.temperature(c.apparent, unit: unit))",
        ].compactMap { $0 }
        let value = Fmt.temperature(c.temperature, unit: unit), caption = WeatherCode.description(c.code)
        return metric("weather", "Weather", value: value, caption: caption, subtitle: parts.joined(separator: " · "),
                      symbol: WeatherCode.symbol(c.code, isDay: c.isDay), keywords: words, copy: "\(value) \(caption)",
                      expanding: settings.value.weather.enabled ? .weather : nil)
    }

    private func ipMetric() -> ModuleCommand {
        let words = ["ip", "ip address", "my ip", "public ip", "local ip", "router", "address"]
        let n = services.monitor.launcherNetwork, local = n?.primaryInterface?.ipv4.first, publicIP = services.monitor.network.publicIP
        let parts = [
            settings.value.network.fetchPublicIP ? "Public \(publicIP ?? "…")" : nil,
            n?.router.map { "Router \($0)" },
            n?.primaryDisplayName,
        ].compactMap { $0 }
        let extra = [
            publicIP.map { ip in ModuleAction("Copy Public IP Address", symbol: "globe") { Pasteboard.copy(ip); return "Copied \(ip)" } },
            local.map { ip in ModuleAction("Copy Local IP Address", symbol: "doc.on.doc") { Pasteboard.copy(ip); return "Copied \(ip)" } },
            ModuleAction("Show Network Details", symbol: ModuleKind.network.symbol) { [weak self] in self?.showDashboard(expanding: .network); return nil },
        ].compactMap { $0 }
        let primaryCopy = local ?? publicIP
        return ModuleCommand(id: "ip", title: "IP Address", subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "),
                             icon: .symbol("point.3.connected.trianglepath.dotted", color), keywords: words + Self.keywords,
                             action: .run { [weak self] in
                                 guard let primaryCopy else { self?.showDashboard(expanding: .network); return nil }
                                 Pasteboard.copy(primaryCopy); return "Copied \(primaryCopy)"
                             })
            .extraActions(extra)
            .metric(value: local ?? (n == nil ? "…" : "Offline"), caption: local != nil ? "Local" : "IP")
    }
}
