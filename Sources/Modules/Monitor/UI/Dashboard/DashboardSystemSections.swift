import SwiftUI
import AppKit

 struct CPUSection: View {
    @ObservedObject var store = Monitor.shared.cpu
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        MetricRow(kind: .cpu, fraction: s.total, value: Fmt.percent(s.total), status: Health.cpu(store)) {
            graph([GraphSeries(values: store.system.values, color: Palette.cpuSystem),
                   GraphSeries(values: store.user.values, color: Palette.cpuUser)], stacked: true)
            CoreBars(values: s.cores, kinds: s.coreKinds, spacing: 3, showLabels: s.coreKinds.contains { $0 != .unknown })
                .frame(height: 36)
            Row("Apps (user)", Fmt.percent(s.user + s.nice))
            Row("System", Fmt.percent(s.system))
            if let t = sensors.sample.cpu { Row("Temperature", Fmt.temperature(t, unit: settings.config.tempUnit)) }
            Row("Load (1 / 5 / 15 min)", s.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  "))
            Row("Uptime", Fmt.duration(s.uptime))
            Row("Chip", "\(ChipInfo.modelName) · \(ChipInfo.physicalCores) cores")
            GroupLabel("Using the most CPU")
            CompactProcesses(rows: store.processes) { String(format: "%.1f%%", $0.cpu) }
        }
    }
}

 struct GPUSection: View {
    @ObservedObject var store = Monitor.shared.gpu
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        MetricRow(kind: .gpu, fraction: s.utilization, value: Fmt.percent(s.utilization)) {
            graph([GraphSeries(values: store.history.values, color: Palette.gpu)])
            if let m = s.memoryUsed { Row("Memory in use", Fmt.memory(m)) }
            if let t = sensors.sample.gpu { Row("Temperature", Fmt.temperature(t, unit: settings.config.tempUnit)) }
            if let v = s.renderer { Row("Renderer", Fmt.percent(v)) }
            if let v = s.tiler { Row("Tiler", Fmt.percent(v)) }
            if let a = s.memoryAllocated { Row("Memory allocated", Fmt.memory(a)) }
            Row("GPU", s.name + (s.coreCount.map { " · \($0) cores" } ?? ""))
        }
    }
}

 struct MemorySection: View {
    @ObservedObject var store = Monitor.shared.memory

    var body: some View {
        let s = store.sample
        let total = Double(max(s.total, 1))
        MetricRow(kind: .memory, fraction: s.usage, value: Fmt.percent(s.usage), status: Health.memory(s)) {
            Row("In use", "\(Fmt.memory(s.used)) of \(Fmt.memory(s.total))")
            Row("Memory pressure", "\(s.pressureName) (\(Fmt.percent(s.pressure)))")
            SegmentBar(segments: [
                (Double(s.app) / total, Palette.memApp),
                (Double(s.wired) / total, Palette.memWired),
                (Double(s.compressed) / total, Palette.memCompressed),
                (Double(s.cached) / total, Palette.memCached),
            ], height: 7)
                .padding(.vertical, 2)
            HStack(spacing: 8) {
                LegendItem(color: Palette.memApp, label: "App", value: Fmt.memoryShort(s.app))
                LegendItem(color: Palette.memWired, label: "Wired", value: Fmt.memoryShort(s.wired))
                LegendItem(color: Palette.memCompressed, label: "Comp", value: Fmt.memoryShort(s.compressed))
                LegendItem(color: Palette.memCached, label: "Cache", value: Fmt.memoryShort(s.cached))
            }
            Row("Free", Fmt.memory(s.free))
            Row("Swap used", "\(Fmt.memory(s.swapUsed)) of \(Fmt.memory(s.swapTotal))")
            Row("Page ins / outs", "\(Self.compact(s.pageIns)) / \(Self.compact(s.pageOuts))")
            graph([GraphSeries(values: store.usage.values, color: Palette.memApp),
                   GraphSeries(values: store.pressure.values, color: Palette.pressure(s.pressureLevel))])
            GroupLabel("Using the most memory")
            CompactProcesses(rows: store.processes) { Fmt.memory($0.memory) }
        }
    }

    static func compact(_ n: UInt64) -> String {
        let v = Double(n)
        if v >= 1e9 { return String(format: "%.1fB", v / 1e9) }
        if v >= 1e6 { return String(format: "%.1fM", v / 1e6) }
        if v >= 1e3 { return String(format: "%.1fK", v / 1e3) }
        return "\(n)"
    }
}

 struct DiskSection: View {
    @ObservedObject var store = Monitor.shared.disk
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared
    @State private var ejectError: String?

    var body: some View {
        let s = store.sample
        let main = s.volume(for: settings.config.disk.volumePath)
        MetricRow(kind: .disk, title: "Disk", fraction: main?.usage ?? 0,
                  value: main.map { "\(Fmt.bytes($0.available)) free" } ?? "—", status: Health.disk(main)) {
            ForEach(s.volumes) { v in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(v.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text("\(Fmt.bytes(v.available)) free of \(Fmt.bytes(v.total))")
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                        if v.isEjectable && !v.isRoot {
                            Button { eject(v) } label: { Image(systemName: "eject.fill").font(.system(size: 9)) }
                                .buttonStyle(.borderless).help("Eject \(v.name)")
                        }
                    }
                    UsageBar(fraction: v.usage, color: Health.disk(v).color, height: 4)
                }
                .padding(.bottom, 2)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { NSWorkspace.shared.open(URL(fileURLWithPath: v.path)) }
            }
            if let ejectError { Text(ejectError).font(.system(size: 10)).foregroundStyle(Palette.bad) }
            Row("Reading", Fmt.rate(s.readRate))
            Row("Writing", Fmt.rate(s.writeRate))
            if let t = sensors.sample.ssd { Row("SSD temperature", Fmt.temperature(t, unit: settings.config.tempUnit)) }
            MirrorGraph(top: GraphSeries(values: store.read.values, color: Palette.diskRead),
                        bottom: GraphSeries(values: store.write.values, color: Palette.diskWrite))
                .frame(height: 30)
            Row("Read / write IOPS", String(format: "%.0f / %.0f", s.readOps, s.writeOps))
            Row("Read / written since boot", "\(Fmt.bytes(s.totalRead)) / \(Fmt.bytes(s.totalWrite))")
            Button("Open Disk Utility…") { AppActions.openApp("com.apple.DiskUtility") }
                .buttonStyle(.link).font(.system(size: 11))
        }
    }

    private func eject(_ v: VolumeInfo) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: v.path))
            ejectError = nil
        } catch {
            ejectError = "Couldn't eject \(v.name): \(error.localizedDescription)"
        }
        Monitor.shared.invalidateVolumes()
    }
}

 struct NetworkSection: View {
    @ObservedObject var store = Monitor.shared.network
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        let bits = settings.config.network.useBits
        let p = s.primaryInterface
        let via = s.wifi.map { $0.ssid ?? "Wi-Fi" } ?? s.primaryDisplayName ?? "Offline"
        MetricRow(kind: .network, middle: s.primary == nil ? "Offline" : nil,
                  value: "↓ \(Fmt.rate(s.inRate, bits: bits))   ↑ \(Fmt.rate(s.outRate, bits: bits))") {
            Row("Connected via", via)
            MirrorGraph(top: GraphSeries(values: store.download.values, color: Palette.netIn),
                        bottom: GraphSeries(values: store.upload.values, color: Palette.netOut), capacity: 90)
                .frame(height: 30)
            Row("Downloaded / uploaded this session", "\(Fmt.bytes(store.sessionIn)) / \(Fmt.bytes(store.sessionOut))")
            if let l = store.latency { Row("Ping (\(settings.config.network.pingHost))", String(format: "%.0f ms", l)) }
            if let ip = p?.ipv4.first { Row("Local IP", ip, copyable: true) }
            if settings.config.network.fetchPublicIP { Row("Public IP", store.publicIP ?? "…", copyable: store.publicIP != nil) }
            if let w = s.wifi {
                GroupLabel("Wi-Fi")
                Row("Network", w.ssid ?? "Hidden (needs Location access)")
                Row("Signal", "\(w.rssi) dBm (\(Self.signalWord(w.rssi)))")
                Row("Band · channel", [w.band, w.channel.map { "ch \($0)" }, w.width].compactMap { $0 }.joined(separator: " · "))
                Row("Link speed", String(format: "%.0f Mbps", w.txRate))
                Row("Standard", w.phyMode)
                Row("Security", w.security)
                Row("Noise · SNR", "\(w.noise) dBm · \(w.rssi - w.noise) dB")
            }
            GroupLabel("Connection")
            if let r = s.router { Row("Router", r, copyable: true) }
            if !s.dns.isEmpty { Row("DNS", s.dns.prefix(2).joined(separator: ", ")) }
            if let v6 = p?.ipv6.first { Row("IPv6", v6, copyable: true) }
            if let mac = p?.mac { Row("MAC", mac, copyable: true) }
            if s.interfaces.count > 1 {
                ForEach(s.interfaces) { i in
                    Row((i.isPrimary ? "● " : "") + i.displayName,
                        "↓ \(Fmt.rate(i.inRate, bits: bits))  ↑ \(Fmt.rate(i.outRate, bits: bits))")
                }
            }
            GroupLabel("Using the most network")
            if store.processes.isEmpty {
                Text("No active transfers").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(store.processes) { proc in
                HStack(spacing: 5) {
                    ProcessIcon(pid: proc.pid)
                    Text(proc.name).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("↓ \(Fmt.rate(proc.inRate, bits: bits))  ↑ \(Fmt.rate(proc.outRate, bits: bits))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 11))
            }
        }
    }

    static func signalWord(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: return "excellent"
        case (-67)...: return "good"
        case (-75)...: return "fair"
        default: return "weak"
        }
    }
}

 struct SensorsSection: View {
    @ObservedObject var store = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        let unit = settings.config.tempUnit
        MetricRow(kind: .sensors, title: "Temperature", middle: Health.temperatureWord(s.cpu),
                  value: Fmt.temperature(s.cpu, unit: unit), status: Health.temperature(s.cpu)) {
            if let v = s.cpu { Row("CPU", Fmt.temperature(v, unit: unit)) }
            if let v = s.gpu { Row("GPU", Fmt.temperature(v, unit: unit)) }
            if let v = s.ssd { Row("SSD", Fmt.temperature(v, unit: unit)) }
            if let v = s.battery { Row("Battery", Fmt.temperature(v, unit: unit)) }
            graph([GraphSeries(values: store.cpuHistory.values, color: Palette.cpuUser),
                   GraphSeries(values: store.gpuHistory.values, color: Palette.gpu)], max: 110)
            if !s.fans.isEmpty {
                GroupLabel("Fans")
                ForEach(s.fans) { f in Row(f.name, "\(Int(f.rpm)) rpm (max \(Int(f.max)))") }
            }
            if !s.power.isEmpty {
                GroupLabel("Power")
                ForEach(s.power) { p in Row(p.name, String(format: "%.1f W", p.value)) }
            }
            if !s.temperatures.isEmpty {
                GroupLabel("All sensors (\(s.temperatures.count))")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 2) {
                        ForEach(s.temperatures) { t in
                            HStack(spacing: 4) {
                                Text(t.name).lineLimit(1).truncationMode(.tail).foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                Text(Fmt.temperature(t.value, unit: unit)).monospacedDigit()
                            }
                            .font(.system(size: 10))
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
            if !s.voltages.isEmpty || !s.currents.isEmpty {
                GroupLabel("Voltage & current")
                ForEach(s.voltages) { v in Row(v.name, String(format: "%.3f V", v.value)) }
                ForEach(s.currents) { c in Row(c.name, String(format: "%.3f A", c.value)) }
            }
        }
    }
}

 struct BatterySection: View {
    @ObservedObject var store = Monitor.shared.battery
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        MetricRow(kind: .battery, fraction: s.percent, value: Fmt.percent(s.percent),
                  valueSymbol: s.isCharging ? "bolt.fill" : (s.isPluggedIn ? "powerplug.fill" : nil),
                  status: Health.battery(s)) {
            Row("Status", s.stateText)
            if s.isCharging, let t = s.timeToFull { Row("Full in", Fmt.minutes(t)) }
            if !s.isPluggedIn { Row("Time left", s.timeToEmpty.map(Fmt.minutes) ?? "Calculating…") }
            if let h = s.health { Row("Battery health", Fmt.percent(h)) }
            if let c = s.cycleCount { Row("Charge cycles", "\(c)") }
            if let p = s.power { Row(p >= 0 ? "Charging at" : "Using", String(format: "%.1f W", abs(p))) }
            if let w = s.adapterWatts { Row("Power adapter", "\(w) W" + (s.adapterName.map { " · \($0)" } ?? "")) }
            if s.lowPowerMode { Row("Low Power Mode", "On") }
            if !s.peripherals.isEmpty {
                GroupLabel("Devices")
                ForEach(s.peripherals) { p in Row(p.name, "\(p.percent)%") }
            }
            GroupLabel("More")
            if let c = s.condition { Row("Condition", c) }
            if let m = s.maxCapacity, let d = s.designCapacity { Row("Full charge / design", "\(m) / \(d) mAh") }
            if let t = s.temperature ?? sensors.sample.battery { Row("Temperature", Fmt.temperature(t, unit: settings.config.tempUnit)) }
            if let v = s.voltage { Row("Voltage", String(format: "%.2f V", v)) }
            if let a = s.amperage { Row("Amperage", String(format: "%.0f mA", a)) }
            graph([GraphSeries(values: store.history.values, color: Palette.good)], capacity: 180)
            Button("Battery Settings…") { AppActions.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension") }
                .buttonStyle(.link).font(.system(size: 11))
        }
    }
}
