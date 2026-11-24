import SwiftUI
import AppKit
import XCastKit

struct CPUSection: View {
    @EnvironmentObject var store: CPUStore
    @EnvironmentObject var sensors: SensorsStore
    @EnvironmentObject var settings: MonitorConfig

    private var statusWord: String {
        switch Health.cpu(store) {
        case .ok: return "Calm"
        case .warn: return "Busy"
        case .bad: return "Heavy"
        }
    }

    var body: some View {
        let s = store.sample
        var stats: [StatItem] = [
            StatItem("Apps", Fmt.percent(s.user + s.nice)),
            StatItem("System", Fmt.percent(s.system)),
        ]
        if let t = sensors.sample.cpu {
            stats.append(StatItem("Temperature", Fmt.temperature(t, unit: settings.value.tempUnit)))
        }
        return MetricRow(kind: .cpu, fraction: s.total, value: Fmt.percent(s.total),
                         status: Health.cpu(store), statusBadge: statusWord) {
            StatStrip(items: stats)
            graph([GraphSeries(values: store.system.values, color: Palette.cpuSystem),
                   GraphSeries(values: store.user.values, color: Palette.cpuUser)], stacked: true)
            GroupLabel("Top Apps")
            CompactProcesses(rows: store.processes) { String(format: "%.1f%%", $0.cpu) }
        }
    }
}

struct GPUSection: View {
    @EnvironmentObject var store: GPUStore
    @EnvironmentObject var sensors: SensorsStore
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let s = store.sample
        var stats: [StatItem] = []
        if let m = s.memoryUsed { stats.append(StatItem("Memory", Fmt.memory(m))) }
        if let t = sensors.sample.gpu { stats.append(StatItem("Temperature", Fmt.temperature(t, unit: settings.value.tempUnit))) }
        if stats.isEmpty, let v = s.renderer { stats.append(StatItem("Renderer", Fmt.percent(v))) }
        return MetricRow(kind: .gpu, fraction: s.utilization, value: Fmt.percent(s.utilization)) {
            if !stats.isEmpty { StatStrip(items: stats) }
            graph([GraphSeries(values: store.history.values, color: Palette.gpu)])
        }
    }
}

struct MemorySection: View {
    @EnvironmentObject var store: MemoryStore

    var body: some View {
        let s = store.sample
        let total = Double(max(s.total, 1))
        let swapText = s.swapUsed > 0 ? Fmt.memory(s.swapUsed) : "None"
        let stats: [StatItem] = [
            StatItem("Used", "\(Fmt.memoryShort(s.used)) / \(Fmt.memoryShort(s.total))"),
            StatItem("Available", Fmt.memory(s.free)),
            StatItem("Swap", swapText),
        ]
        MetricRow(kind: .memory, fraction: s.usage, value: Fmt.percent(s.usage),
                  status: Health.memory(s), statusBadge: s.pressureName) {
            StatStrip(items: stats)
            VStack(alignment: .leading, spacing: 6) {
                SegmentBar(segments: [
                    (Double(s.app) / total, Palette.memApp),
                    (Double(s.wired) / total, Palette.memWired),
                    (Double(s.compressed) / total, Palette.memCompressed),
                    (Double(s.cached) / total, Palette.memCached),
                ], height: 7)
                HStack(spacing: 12) {
                    LegendItem(color: Palette.memApp, label: "App", value: Fmt.memoryShort(s.app))
                    LegendItem(color: Palette.memWired, label: "Wired", value: Fmt.memoryShort(s.wired))
                    LegendItem(color: Palette.memCompressed, label: "Compressed", value: Fmt.memoryShort(s.compressed))
                    LegendItem(color: Palette.memCached, label: "Cached", value: Fmt.memoryShort(s.cached))
                }
            }
            GroupLabel("Top Apps")
            CompactProcesses(rows: store.processes) { Fmt.memory($0.memory) }
        }
    }
}

struct DiskSection: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var store: DiskStore
    @EnvironmentObject var sensors: SensorsStore
    @EnvironmentObject var settings: MonitorConfig
    @State private var ejectError: String?

    var body: some View {
        let s = store.sample
        let main = s.volume(for: settings.value.disk.volumePath)
        var stats: [StatItem] = [
            StatItem("Read", Fmt.rate(s.readRate)),
            StatItem("Write", Fmt.rate(s.writeRate)),
        ]
        if let t = sensors.sample.ssd {
            stats.append(StatItem("Temperature", Fmt.temperature(t, unit: settings.value.tempUnit)))
        }
        return MetricRow(kind: .disk, title: "Disks", fraction: main?.usage ?? 0,
                         value: main.map { "\(Fmt.bytes($0.available)) free" } ?? "—", status: Health.disk(main)) {
            VStack(spacing: 10) {
                ForEach(s.volumes) { v in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(v.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text("\(Fmt.bytes(v.available)) free of \(Fmt.bytes(v.total))")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            if v.isEjectable && !v.isRoot {
                                Button { eject(v) } label: { Image(systemName: "eject.fill").font(.system(size: 10)) }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.secondary)
                                    .help("Eject \(v.name)")
                            }
                        }
                        UsageBar(fraction: v.usage, color: Health.disk(v).color, height: 5)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { NSWorkspace.shared.open(URL(fileURLWithPath: v.path)) }
                }
            }
            if let ejectError { Text(ejectError).font(.system(size: 11)).foregroundStyle(Palette.bad) }
            StatStrip(items: stats)
            Button("Open Disk Utility") { MonitorServices.openApp("com.apple.DiskUtility") }
                .buttonStyle(.link)
                .font(.system(size: 12))
        }
    }

    private func eject(_ v: VolumeInfo) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: v.path))
            ejectError = nil
        } catch {
            ejectError = "Couldn't eject \(v.name): \(error.localizedDescription)"
        }
        services.monitor.invalidateVolumes()
    }
}

struct NetworkSection: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let s = store.sample
        let bits = settings.value.network.useBits
        let p = s.primaryInterface
        let via = s.wifi.map { $0.ssid ?? "Wi-Fi" } ?? s.primaryDisplayName ?? "Offline"
        var stats: [StatItem] = [
            StatItem("Download", Fmt.rate(s.inRate, bits: bits)),
            StatItem("Upload", Fmt.rate(s.outRate, bits: bits)),
        ]
        if let l = store.latency {
            stats.append(StatItem("Ping", String(format: "%.0f ms", l)))
        } else if let w = s.wifi {
            stats.append(StatItem("Signal", Self.signalWord(w.rssi)))
        }
        return MetricRow(kind: .network, middle: via,
                         value: s.primary == nil ? "Offline" : "↓ \(Fmt.rate(s.inRate, bits: bits))") {
            StatStrip(items: stats)
            MirrorGraph(top: GraphSeries(values: store.download.values, color: Palette.netIn),
                        bottom: GraphSeries(values: store.upload.values, color: Palette.netOut), capacity: 90)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous))
            if let ip = p?.ipv4.first { Row("Local IP", ip, copyable: true) }
            if settings.value.network.fetchPublicIP, let pub = store.publicIP { Row("Public IP", pub, copyable: true) }
            if !store.processes.isEmpty {
                GroupLabel("Active Apps")
                VStack(spacing: 4) {
                    ForEach(store.processes.prefix(4)) { proc in
                        HStack(spacing: 8) {
                            ProcessIcon(pid: proc.pid)
                            Text(proc.name).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text("↓ \(Fmt.rate(proc.inRate, bits: bits))  ↑ \(Fmt.rate(proc.outRate, bits: bits))")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    static func signalWord(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: return "Excellent"
        case (-67)...: return "Good"
        case (-75)...: return "Fair"
        default: return "Weak"
        }
    }
}

struct SensorsSection: View {
    @EnvironmentObject var store: SensorsStore
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let s = store.sample
        let unit = settings.value.tempUnit
        var temps: [StatItem] = []
        if let v = s.cpu { temps.append(StatItem("CPU", Fmt.temperature(v, unit: unit))) }
        if let v = s.gpu { temps.append(StatItem("GPU", Fmt.temperature(v, unit: unit))) }
        if let v = s.ssd { temps.append(StatItem("SSD", Fmt.temperature(v, unit: unit))) }
        if let v = s.battery { temps.append(StatItem("Battery", Fmt.temperature(v, unit: unit))) }
        return MetricRow(kind: .sensors, title: "Temperature",
                         value: Fmt.temperature(s.cpu, unit: unit),
                         status: Health.temperature(s.cpu), statusBadge: Health.temperatureWord(s.cpu)) {
            if !temps.isEmpty { StatStrip(items: Array(temps.prefix(4))) }
            graph([GraphSeries(values: store.cpuHistory.values, color: Palette.cpuUser),
                   GraphSeries(values: store.gpuHistory.values, color: Palette.gpu)], max: 110)
            if !s.fans.isEmpty {
                ForEach(s.fans) { f in
                    Row(f.name, f.rpm > 0 ? "\(Int(f.rpm)) rpm" : "Silent")
                }
            }
            if let total = s.systemPower {
                Row("Power draw", String(format: "%.1f W", total))
            }
        }
    }
}

struct BatterySection: View {
    @EnvironmentObject var store: BatteryStore
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let s = store.sample
        var stats: [StatItem] = []
        if s.isCharging, let t = s.timeToFull {
            stats.append(StatItem("Full in", Fmt.minutes(t)))
        } else if !s.isPluggedIn {
            stats.append(StatItem("Time left", s.timeToEmpty.map(Fmt.minutes) ?? "—"))
        } else {
            stats.append(StatItem("Power", "Plugged in"))
        }
        if let p = s.power {
            stats.append(StatItem(p >= 0 ? "Charging" : "Using", String(format: "%.1f W", abs(p))))
        }
        if let h = s.health {
            stats.append(StatItem("Health", Fmt.percent(h)))
        }
        return MetricRow(kind: .battery, fraction: s.percent, middle: s.stateText,
                         value: Fmt.percent(s.percent),
                         valueSymbol: s.isCharging ? "bolt.fill" : (s.isPluggedIn ? "powerplug.fill" : nil),
                         status: Health.battery(s)) {
            StatStrip(items: stats)
            if let c = s.cycleCount { Row("Charge cycles", "\(c)") }
            if let w = s.adapterWatts { Row("Adapter", "\(w) W") }
            if s.lowPowerMode { Row("Low Power Mode", "On") }
            if !s.peripherals.isEmpty {
                GroupLabel("Connected Devices")
                ForEach(s.peripherals) { p in Row(p.name, "\(p.percent)%") }
            }
            Button("Battery Settings") { MonitorServices.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension") }
                .buttonStyle(.link)
                .font(.system(size: 12))
        }
    }
}
