import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
extension MonitorModule {
    func metricCommands() -> [ModuleCommand] {
        var list = [cpuMetric(), memoryMetric(), gpuMetric(), diskMetric(), networkMetric()]
        if BatteryReader.hasBattery { list.append(batteryMetric()) }
        list += [temperatureMetric(), weatherMetric(), ipMetric()]
        return list
    }

    func metric(_ id: String, _ title: String, value: String, caption: String, subtitle: String?,
                        symbol: String, keywords: [String], copy: String? = nil, expanding kind: ModuleKind?,
                        extra: [ModuleAction] = []) -> ModuleCommand {
        var actions = extra
        if let copy {
            actions.insert(ModuleAction("Copy \(title)", symbol: "doc.on.doc") {
                Pasteboard.copy(copy)
                return "Copied \(copy)"
            }, at: 0)
        }
        actions.append(ModuleAction("Open Activity Monitor", symbol: "waveform.path.ecg") {
            AppActions.openActivityMonitor()
            return nil
        })
        return ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                             keywords: keywords + Self.keywords,
                             action: monitorAction(selecting: kind),
                             extraActions: actions, display: .metric(value: value, caption: caption))
    }

    func cpuMetric() -> ModuleCommand {
        let words = ["cpu", "processor", "load", "usage"]
        guard let c = readings?.cpu else {
            return metric("cpu", "CPU Usage", value: "…", caption: "CPU", subtitle: "Measuring…",
                          symbol: ModuleKind.cpu.symbol, keywords: words, expanding: .cpu)
        }
        let load = c.loadAverage.first.map { String(format: "%.2f", $0) } ?? "—"
        let subtitle = "Apps \(Fmt.percent(c.user + c.nice)) · System \(Fmt.percent(c.system)) · Load \(load) · Up \(Fmt.duration(c.uptime))"
        return metric("cpu", "CPU Usage", value: Fmt.percent(c.total), caption: "CPU", subtitle: subtitle,
                      symbol: ModuleKind.cpu.symbol, keywords: words, copy: Fmt.percent(c.total), expanding: .cpu)
    }

    func memoryMetric() -> ModuleCommand {
        let words = ["memory", "ram", "swap", "pressure"]
        guard let m = readings?.memory, m.total > 0 else {
            return metric("memory", "Memory Usage", value: "…", caption: "Memory", subtitle: nil,
                          symbol: ModuleKind.memory.symbol, keywords: words, expanding: .memory)
        }
        let subtitle = "\(Fmt.memory(m.used)) of \(Fmt.memory(m.total)) · Pressure \(m.pressureName) · Swap \(Fmt.memory(m.swapUsed))"
        return metric("memory", "Memory Usage", value: Fmt.percent(m.usage), caption: "Memory", subtitle: subtitle,
                      symbol: ModuleKind.memory.symbol, keywords: words, copy: Fmt.percent(m.usage), expanding: .memory)
    }

    func gpuMetric() -> ModuleCommand {
        let words = ["gpu", "graphics"]
        guard let g = readings?.gpu else {
            return metric("gpu", "GPU Usage", value: "…", caption: "GPU", subtitle: nil,
                          symbol: ModuleKind.gpu.symbol, keywords: words, expanding: .gpu)
        }
        var parts = [g.name + (g.coreCount.map { " · \($0) cores" } ?? "")]
        if let used = g.memoryUsed { parts.append("\(Fmt.memory(used)) in use") }
        return metric("gpu", "GPU Usage", value: Fmt.percent(g.utilization), caption: "GPU",
                      subtitle: parts.joined(separator: " · "), symbol: ModuleKind.gpu.symbol, keywords: words,
                      copy: Fmt.percent(g.utilization), expanding: .gpu)
    }

    func diskMetric() -> ModuleCommand {
        let words = ["disk", "storage", "ssd", "free space", "drive", "volume"]
        guard let d = readings?.disk, let v = d.volume(for: settings.config.disk.volumePath) else {
            return metric("disk", "Disk Space", value: "…", caption: "Free", subtitle: nil,
                          symbol: ModuleKind.disk.symbol, keywords: words, expanding: .disk)
        }
        var subtitle = "\(v.name) · \(Fmt.percent(v.usage)) of \(Fmt.bytes(v.total)) used"
        if !(readings?.diskRatesPending ?? false) {
            subtitle += " · Read \(Fmt.rate(d.readRate)) · Write \(Fmt.rate(d.writeRate))"
        }
        return metric("disk", "Disk Space", value: Fmt.bytes(v.available), caption: "Free", subtitle: subtitle,
                      symbol: ModuleKind.disk.symbol, keywords: words, copy: "\(Fmt.bytes(v.available)) free", expanding: .disk)
    }

    func networkMetric() -> ModuleCommand {
        let words = ["network", "internet", "speed", "bandwidth", "download", "upload", "wifi", "wi-fi", "ethernet"]
        guard let n = readings?.network else {
            return metric("network", "Network Speed", value: "…", caption: "↓ Download  ↑ Upload", subtitle: nil,
                          symbol: ModuleKind.network.symbol, keywords: words, expanding: .network)
        }
        var parts: [String] = []
        if n.primary == nil {
            parts.append("Offline")
        } else if let w = n.wifi {
            parts.append("Wi-Fi " + (w.ssid.map { "“\($0)”" } ?? "(name needs Location access)"))
            parts.append("\(w.rssi) dBm, \(Self.signalWord(w.rssi))")
        } else if let name = n.primaryDisplayName {
            parts.append(name)
        }
        if let ip = n.primaryInterface?.ipv4.first { parts.append(ip) }
        let pending = readings?.networkRatesPending ?? false
        let value = pending ? "…" : "↓ \(Fmt.rate(n.inRate, bits: bits))  ↑ \(Fmt.rate(n.outRate, bits: bits))"
        return metric("network", "Network Speed", value: value, caption: "↓ Download  ↑ Upload",
                      subtitle: parts.joined(separator: " · "), symbol: ModuleKind.network.symbol, keywords: words,
                      copy: pending ? nil : value, expanding: .network)
    }

    func batteryMetric() -> ModuleCommand {
        let words = ["battery", "charge", "charging", "power"]
        guard let b = readings?.battery, b.present else {
            return metric("battery", "Battery", value: "…", caption: "Battery", subtitle: nil,
                          symbol: ModuleKind.battery.symbol, keywords: words, expanding: .battery)
        }
        var parts: [String] = []
        if b.isCharging, let t = b.timeToFull {
            parts.append("Full in \(Fmt.minutes(t))")
        } else if !b.isPluggedIn {
            parts.append(b.timeToEmpty.map { "\(Fmt.minutes($0)) left" } ?? "Calculating time left…")
        } else {
            parts.append("Plugged in")
        }
        if let c = b.condition { parts.append("Condition \(c)") }
        if b.lowPowerMode { parts.append("Low Power Mode") }
        return metric("battery", "Battery", value: Fmt.percent(b.percent), caption: b.stateText,
                      subtitle: parts.joined(separator: " · "), symbol: b.symbol, keywords: words,
                      copy: Fmt.percent(b.percent), expanding: .battery)
    }

    func temperatureMetric() -> ModuleCommand {
        let words = ["temperature", "temp", "heat", "thermal", "fan", "sensors"]
        guard let s = readings?.sensors, s.cpu != nil || s.gpu != nil else {
            return metric("temperature", "Temperature", value: "—", caption: "CPU",
                          subtitle: readings?.sensors == nil ? "Measuring…" : "No temperature sensors found",
                          symbol: ModuleKind.sensors.symbol, keywords: words, expanding: .sensors)
        }
        var parts: [String] = []
        if let g = s.gpu { parts.append("GPU \(Fmt.temperature(g, unit: unit))") }
        if let d = s.ssd { parts.append("SSD \(Fmt.temperature(d, unit: unit))") }
        if let f = s.fans.first { parts.append(Fmt.rpm(f.rpm)) }
        if let p = s.systemPower { parts.append(String(format: "%.0f W", p)) }
        let value = Fmt.temperature(s.cpu ?? s.gpu, unit: unit)
        let word = Health.temperatureWord(s.cpu ?? s.gpu)
        return metric("temperature", "Temperature", value: value, caption: s.cpu != nil ? "CPU · \(word)" : "GPU · \(word)",
                      subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "), symbol: ModuleKind.sensors.symbol,
                      keywords: words, copy: value, expanding: .sensors)
    }

    func weatherMetric() -> ModuleCommand {
        let words = ["weather", "forecast", "rain", "outside"]
        let store = WeatherStore.shared
        guard store.hasLocation else {
            return ModuleCommand(id: "weather", title: "Weather", subtitle: "Choose a city in System Monitor settings",
                                 symbol: ModuleKind.weather.symbol, color: color, keywords: words + Self.keywords,
                                 action: .run { [weak self] in
                                     self?.openSettings()
                                     return nil
                                 },
                                 display: .metric(value: "—", caption: "No location"))
        }
        guard let c = store.current else {
            return metric("weather", "Weather", value: "…", caption: "Weather",
                          subtitle: store.error ?? "Loading from Open-Meteo…", symbol: ModuleKind.weather.symbol,
                          keywords: words, expanding: nil)
        }
        var parts: [String] = []
        if !store.placeName.isEmpty { parts.append(store.placeName) }
        if let d = store.daily.first {
            parts.append("High \(Fmt.temperature(d.high, unit: unit)) / Low \(Fmt.temperature(d.low, unit: unit))")
            parts.append("Rain \(d.precipitationChance)%")
        }
        parts.append("Feels like \(Fmt.temperature(c.apparent, unit: unit))")
        let value = Fmt.temperature(c.temperature, unit: unit)
        let caption = WeatherCode.description(c.code)
        let kind: ModuleKind? = settings.config.weather.enabled ? .weather : nil
        return metric("weather", "Weather", value: value, caption: caption, subtitle: parts.joined(separator: " · "),
                      symbol: WeatherCode.symbol(c.code, isDay: c.isDay), keywords: words,
                      copy: "\(value) \(caption)", expanding: kind)
    }

    func ipMetric() -> ModuleCommand {
        let words = ["ip", "ip address", "my ip", "public ip", "local ip", "router", "address"]
        let n = readings?.network
        let local = n?.primaryInterface?.ipv4.first
        let fetchPublic = settings.config.network.fetchPublicIP
        let publicIP = readings?.currentPublicIP
        var parts: [String] = []
        if fetchPublic { parts.append("Public \(publicIP ?? "…")") }
        if let router = n?.router { parts.append("Router \(router)") }
        if let name = n?.primaryDisplayName { parts.append(name) }
        var extra: [ModuleAction] = []
        if let publicIP {
            extra.append(ModuleAction("Copy Public IP Address", symbol: "globe") {
                Pasteboard.copy(publicIP)
                return "Copied \(publicIP)"
            })
        }
        if let local {
            extra.append(ModuleAction("Copy Local IP Address", symbol: "doc.on.doc") {
                Pasteboard.copy(local)
                return "Copied \(local)"
            })
        }
        extra.append(ModuleAction("Show Network Details", symbol: ModuleKind.network.symbol) { [weak self] in
            self?.showDashboard(expanding: .network)
            return nil
        })
        let value = local ?? (n == nil ? "…" : "Offline")
        let primaryCopy = local ?? publicIP
        return ModuleCommand(id: "ip", title: "IP Address", subtitle: parts.isEmpty ? nil : parts.joined(separator: " · "),
                             symbol: "point.3.connected.trianglepath.dotted", color: color,
                             keywords: words + Self.keywords,
                             action: .run { [weak self] in
                                 guard let primaryCopy else {
                                     self?.showDashboard(expanding: .network)
                                     return nil
                                 }
                                 Pasteboard.copy(primaryCopy)
                                 return "Copied \(primaryCopy)"
                             },
                             extraActions: extra, display: .metric(value: value, caption: local != nil ? "Local" : "IP"))
    }
}
