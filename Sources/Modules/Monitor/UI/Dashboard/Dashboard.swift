import SwiftUI
import AppKit

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The dropdown: a status line, then one uniform row per category. Click a row for details.
struct Dashboard: View {
    static let width: CGFloat = 340

    @ObservedObject var settings = AppSettings.shared
    @State private var contentHeight: CGFloat = 400

    var body: some View {
        let kinds = settings.config.enabledModules
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 90
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                DashboardSections(kinds: kinds)
                    .background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
            }
            .scrollIndicators(contentHeight > maxHeight ? .automatic : .never)
            .frame(height: min(max(contentHeight, 60), maxHeight))
            .onPreferenceChange(HeightKey.self) { h in
                if abs(h - contentHeight) > 0.5 { contentHeight = h }
            }
            Divider()
            DashboardFooter()
        }
        .frame(width: Self.width)
        .onAppear {
            if settings.config.time.showEvents { CalendarStore.shared.reload() }
            if settings.config.weather.enabled {
                let w = WeatherStore.shared
                if w.lastUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true { w.refresh() }
            }
        }
    }
}

/// Status line + every enabled row (the scrollable body of the dropdown).
struct DashboardSections: View {
    let kinds: [ModuleKind]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if kinds.isEmpty {
                VStack(spacing: 8) {
                    Text("Nothing to show yet.").font(.system(size: 13))
                    Button("Choose What to Show…") { AppActions.openSettings() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                StatusLine(kinds: kinds)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                VStack(spacing: 0) {
                    ForEach(kinds) { DashboardSection(kind: $0) }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            }
        }
    }
}

/// "Everything looks normal", or one plain sentence per problem.
private struct StatusLine: View {
    let kinds: [ModuleKind]
    @ObservedObject var cpu = Monitor.shared.cpu
    @ObservedObject var memory = Monitor.shared.memory
    @ObservedObject var disk = Monitor.shared.disk
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var battery = Monitor.shared.battery
    @ObservedObject var network = Monitor.shared.network

    var body: some View {
        let issues = Health.issues(kinds: kinds)
        VStack(alignment: .leading, spacing: 5) {
            if issues.isEmpty {
                Label("Everything looks normal", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.good)
            } else {
                ForEach(issues) { issue in
                    Label(issue.text, systemImage: issue.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(issue.status.color)
                        .onTapGesture { DashboardState.shared.expanded.insert(issue.kind) }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill((issues.first?.status.color ?? Palette.good).opacity(0.12)))
    }
}

private struct DashboardFooter: View {
    @ObservedObject var state = DashboardState.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let kinds = Set(settings.config.enabledModules)
        let anyOpen = !state.expanded.isDisjoint(with: kinds)
        HStack(spacing: 14) {
            Button(anyOpen ? "Hide Details" : "Show All Details") {
                state.expanded = anyOpen ? [] : kinds
            }
            Spacer()
            Button { AppActions.openActivityMonitor() } label: { Image(systemName: "waveform.path.ecg") }
                .help("Open Activity Monitor")
            Button { AppActions.openSettings() } label: { Image(systemName: "gearshape") }
                .help("System Monitor Settings…")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

struct DashboardSection: View {
    let kind: ModuleKind
    var body: some View {
        switch kind {
        case .cpu: CPUSection()
        case .gpu: GPUSection()
        case .memory: MemorySection()
        case .disk: DiskSection()
        case .network: NetworkSection()
        case .sensors: SensorsSection()
        case .battery: BatterySection()
        case .time: TimeSection()
        case .weather: WeatherSection()
        }
    }
}

private func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false, capacity: Int = 90) -> some View {
    AreaGraph(series: series, maxValue: max, capacity: capacity, stacked: stacked, showGrid: false)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))
}

// MARK: - CPU

private struct CPUSection: View {
    @ObservedObject var store = Monitor.shared.cpu
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let s = store.sample
        let r = store.reader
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
            Row("Chip", "\(r.modelName) · \(r.physicalCores) cores")
            GroupLabel("Using the most CPU")
            CompactProcesses(rows: store.processes) { String(format: "%.1f%%", $0.cpu) }
        }
    }
}

// MARK: - GPU

private struct GPUSection: View {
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

// MARK: - Memory

private struct MemorySection: View {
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

// MARK: - Disks

private struct DiskSection: View {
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

// MARK: - Network

private struct NetworkSection: View {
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

// MARK: - Temperature (sensors)

private struct SensorsSection: View {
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

// MARK: - Battery

private struct BatterySection: View {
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

// MARK: - Time

private struct TimeSection: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var calendar = CalendarStore.shared
    @State private var monthOffset = 0

    var body: some View {
        // The row and the world clocks show minutes, not seconds, so a 1 Hz timeline
        // only woke the dropdown. `.everyMinute` still rolls over on the minute.
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            MetricRow(kind: .time, middle: now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                      value: now.formatted(date: .omitted, time: .shortened)) {
                let clocks = settings.config.time.worldClocks.compactMap(TimeZone.init(identifier:))
                ForEach(clocks, id: \.identifier) { tz in
                    Row(Self.city(tz), Self.clock(now, tz))
                }
                MonthGrid(offset: $monthOffset, today: now)
                if settings.config.time.showEvents {
                    GroupLabel("Upcoming")
                    if !calendar.authorized {
                        Button("Allow Calendar Access") { calendar.requestAccess() }.font(.system(size: 11))
                    } else if calendar.events.isEmpty {
                        Text("Nothing scheduled this week").font(.system(size: 11)).foregroundStyle(.secondary)
                    } else {
                        ForEach(calendar.events.prefix(6)) { EventRow(event: $0) }
                    }
                }
            }
        }
    }

    static func city(_ tz: TimeZone) -> String {
        tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier
    }

    private static var formatters: [String: DateFormatter] = [:]

    static func clock(_ d: Date, _ tz: TimeZone) -> String {
        let f = formatters[tz.identifier] ?? {
            let f = DateFormatter()
            f.timeZone = tz
            f.dateFormat = DateFormatter.dateFormat(fromTemplate: "EEE j:mm", options: 0, locale: .current)
            formatters[tz.identifier] = f
            return f
        }()
        return f.string(from: d)
    }
}

// MARK: - Weather

private struct WeatherSection: View {
    @ObservedObject var store = WeatherStore.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let unit = settings.config.tempUnit
        let c = store.current
        MetricRow(kind: .weather,
                  middle: c.map { WeatherCode.description($0.code) } ?? (store.error == nil ? "Loading…" : "Set a location"),
                  value: c.map { Fmt.temperature($0.temperature, unit: unit) } ?? "—",
                  valueSymbol: c.map { WeatherCode.symbol($0.code, isDay: $0.isDay) }) {
            if let e = store.error {
                Text(e).font(.system(size: 11)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true)
            }
            if let c {
                if !store.placeName.isEmpty { Row("Location", store.placeName) }
                if let d = store.daily.first {
                    Row("High / low", "\(Fmt.temperature(d.high, unit: unit)) / \(Fmt.temperature(d.low, unit: unit))")
                    Row("Chance of rain", "\(d.precipitationChance)%")
                }
                Row("Feels like", Fmt.temperature(c.apparent, unit: unit))
                Row("Humidity", String(format: "%.0f%%", c.humidity))
                Row("Wind", Self.wind(c))
                if let uv = c.uvIndex { Row("UV index", String(format: "%.0f", uv)) }
                if let d = store.daily.first, let r = d.sunrise, let ss = d.sunset {
                    Row("Sunrise / sunset", "\(r.formatted(date: .omitted, time: .shortened)) / \(ss.formatted(date: .omitted, time: .shortened))")
                }
                Row("Pressure", String(format: "%.0f hPa", c.pressure))
                GroupLabel("Next hours")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.hourly) { h in
                            VStack(spacing: 2) {
                                Text(h.time.formatted(.dateTime.hour())).font(.system(size: 9)).foregroundStyle(.secondary)
                                Image(systemName: WeatherCode.symbol(h.code, isDay: h.isDay))
                                    .symbolRenderingMode(.multicolor).font(.system(size: 11)).frame(height: 14)
                                Text(Fmt.temperature(h.temperature, unit: unit)).font(.system(size: 10, weight: .medium))
                            }
                        }
                    }
                }
                GroupLabel("This week")
                ForEach(store.daily) { d in
                    HStack(spacing: 8) {
                        Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                            .frame(width: 40, alignment: .leading)
                        Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor).frame(width: 18)
                        Spacer()
                        Text("\(Fmt.temperature(d.high, unit: unit)) / \(Fmt.temperature(d.low, unit: unit))")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11))
                }
            }
            HStack {
                if let u = store.lastUpdated {
                    Text("Updated \(u.formatted(date: .omitted, time: .shortened)) · Open-Meteo")
                        .font(.system(size: 9.5)).foregroundStyle(.secondary)
                }
                Spacer()
                if store.loading { ProgressView().controlSize(.mini) }
                Button("Refresh") { store.refresh() }.buttonStyle(.link)
                Button("Location…") { AppActions.openSettings() }.buttonStyle(.link)
            }
            .font(.system(size: 11))
        }
    }

    static func wind(_ c: WeatherCurrent) -> String {
        let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let d = dirs[Int((c.windDirection + 22.5) / 45) % 8]
        if Locale.current.measurementSystem == .us { return String(format: "%.0f mph %@", c.windSpeed * 0.621371, d) }
        return String(format: "%.0f km/h %@", c.windSpeed, d)
    }
}
