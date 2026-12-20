import AppKit
import SwiftUI
import XCastKit

struct DashboardSection: View {
    let kind: ModuleKind
    @Environment(MonitorServices.self) private var services
    @State private var ejectError: String?
    @State private var monthOffset = 0

    var body: some View {
        switch kind {
        case .cpu: cpuSection; case .gpu: gpuSection; case .memory: memorySection; case .disk: diskSection; case .network: networkSection
        case .sensors: sensorsSection; case .battery: batterySection; case .time: timeSection; case .weather: weatherSection
        }
    }

    private func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false) -> some View {
        AreaGraph(series: series, maxValue: max, stacked: stacked, showGrid: true, showLiveDot: true).frame(height: 98)
            .overlay { if !series.contains(where: { $0.values.count > 1 }) { Text("Collecting samples…").font(.callout).foregroundStyle(.secondary) } }
            .padding(.vertical, 6).xcastElevated(cornerRadius: 14).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var cpuSection: some View {
        let s = services.monitor.shadow.cpu, status = Health.cpu(services.monitor.shadow.cpuTotal)
        let stats = [StatItem("Apps", Fmt.percent(s.user + s.nice)), StatItem("System", Fmt.percent(s.system))]
            + (services.monitor.shadow.sensors.cpu.map { [StatItem("Temperature", Fmt.temperature($0, unit: services.config.tempUnit))] } ?? [])
        return MetricRow(kind: .cpu, fraction: s.total, value: Fmt.percent(s.total), status: status, statusBadge: status == .bad ? "Heavy" : (status == .warn ? "Busy" : "Calm")) {
            StatStrip(items: stats)
            graph([GraphSeries(values: services.monitor.shadow.cpuSystem.values, color: Palette.cpuSystem), GraphSeries(values: services.monitor.shadow.cpuUser.values, color: Palette.cpuUser)], stacked: true)
            GroupLabel("Top Apps")
            CompactProcesses(items: services.monitor.cpuProcesses.prefix(5).map { ProcessDisplayItem(id: "\($0.pid)", pid: $0.pid, name: $0.name, value: String(format: "%.1f%%", $0.cpu)) })
        }
    }

    private var gpuSection: some View {
        let s = services.monitor.shadow.gpu
        var stats = [s.memoryUsed.map { StatItem("Memory", Fmt.memory($0)) }, services.monitor.shadow.sensors.gpu.map { StatItem("Temperature", Fmt.temperature($0, unit: services.config.tempUnit)) }].compactMap { $0 }
        if stats.isEmpty, let v = s.renderer { stats.append(StatItem("Renderer", Fmt.percent(v))) }
        return MetricRow(kind: .gpu, fraction: s.utilization, value: Fmt.percent(s.utilization)) {
            if !stats.isEmpty { StatStrip(items: stats) }
            graph([GraphSeries(values: services.monitor.shadow.gpuHistory.values, color: Palette.gpu)])
        }
    }

    private var memorySection: some View {
        let s = services.monitor.shadow.memory, total = Double(max(s.total, 1))
        let legend: [(Color, String, UInt64)] = [(Palette.memApp, "App", s.app), (Palette.memWired, "Wired", s.wired), (Palette.memCompressed, "Compressed", s.compressed), (Palette.memCached, "Cached", s.cached)]
        return MetricRow(kind: .memory, fraction: s.usage, value: Fmt.percent(s.usage), status: Health.memory(s), statusBadge: s.pressureName) {
            StatStrip(items: [StatItem("Used", "\(Fmt.memoryShort(s.used)) / \(Fmt.memoryShort(s.total))"), StatItem("Available", Fmt.memory(s.free)), StatItem("Swap", s.swapUsed > 0 ? Fmt.memory(s.swapUsed) : "None")])
            VStack(alignment: .leading, spacing: 6) {
                SegmentBar(segments: legend.map { (Double($0.2) / total, $0.0) }, height: 7)
                HStack(spacing: 12) {
                    ForEach(legend, id: \.1) { color, label, bytes in
                        HStack(spacing: 5) { Circle().fill(color).frame(width: 6, height: 6); Text(label).foregroundStyle(XCastSurface.secondaryInk); Text(Fmt.memoryShort(bytes)).monospacedDigit().foregroundStyle(.primary) }
                            .font(.system(size: 11.5, weight: .medium)).lineLimit(1).fixedSize()
                    }
                }
            }
            GroupLabel("Top Apps")
            CompactProcesses(items: services.monitor.memoryProcesses.prefix(5).map { ProcessDisplayItem(id: "\($0.pid)", pid: $0.pid, name: $0.name, value: Fmt.memory($0.memory)) })
        }
    }

    private var diskSection: some View {
        let s = services.monitor.shadow.disk, main = s.volume(for: services.config.disk.volumePath)
        let stats = [StatItem("Read", Fmt.rate(s.readRate)), StatItem("Write", Fmt.rate(s.writeRate))] + (services.monitor.shadow.sensors.ssd.map { [StatItem("Temperature", Fmt.temperature($0, unit: services.config.tempUnit))] } ?? [])
        return MetricRow(kind: .disk, title: "Disks", fraction: main?.usage ?? 0, value: main.map { "\(Fmt.bytes($0.available)) free" } ?? "—", status: Health.disk(main)) {
            VStack(spacing: 10) {
                ForEach(s.volumes) { v in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(v.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1); Spacer()
                            Text("\(Fmt.bytes(v.available)) free of \(Fmt.bytes(v.total))").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.secondary)
                            if v.isEjectable && !v.isRoot {
                                Button {
                                    do { try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: v.path)); ejectError = nil }
                                    catch { ejectError = "Couldn't eject \(v.name): \(error.localizedDescription)" }
                                    services.monitor.invalidateVolumes()
                                } label: { Image(systemName: "eject.fill").font(.system(size: 10)) }.buttonStyle(.borderless).foregroundStyle(.secondary).help("Eject \(v.name)")
                            }
                        }
                        SegmentBar(segments: [(v.usage, Health.disk(v).color)], height: 5)
                    }.contentShape(Rectangle()).onTapGesture(count: 2) { NSWorkspace.shared.open(URL(fileURLWithPath: v.path)) }
                }
            }
            if let ejectError { Text(ejectError).font(.system(size: 11)).foregroundStyle(Palette.bad) }
            StatStrip(items: stats)
            Button("Open Disk Utility") { MonitorServices.openApp("com.apple.DiskUtility") }.buttonStyle(.link).font(.system(size: 12))
        }
    }

    private var networkSection: some View {
        let m = services.monitor, s = m.shadow.network, bits = services.config.network.useBits
        let via = s.wifi.map { $0.ssid ?? "Wi-Fi" } ?? s.primaryDisplayName ?? "Offline"
        var stats = [StatItem("Download", Fmt.rate(s.inRate, bits: bits)), StatItem("Upload", Fmt.rate(s.outRate, bits: bits))]
        if let l = m.latency { stats.append(StatItem("Ping", String(format: "%.0f ms", l))) } else if let w = s.wifi { stats.append(StatItem("Signal", Fmt.signalWord(w.rssi))) }
        let peak = max(m.shadow.netDown.values.max() ?? 0, m.shadow.netUp.values.max() ?? 0, 1) * 1.1
        return MetricRow(kind: .network, middle: via, value: s.primary == nil ? "Offline" : "↓ \(Fmt.rate(s.inRate, bits: bits))") {
            StatStrip(items: stats)
            VStack(spacing: 1) {
                AreaGraph(series: [GraphSeries(values: m.shadow.netDown.values, color: Palette.netIn)], maxValue: peak, showGrid: false, showLiveDot: true)
                AreaGraph(series: [GraphSeries(values: m.shadow.netUp.values, color: Palette.netOut)], maxValue: peak, showGrid: false, showLiveDot: true).scaleEffect(x: 1, y: -1)
            }.frame(height: 88).padding(.vertical, 4).xcastElevated(cornerRadius: 14).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let ip = s.primaryInterface?.ipv4.first { Row("Local IP", ip, copyable: true) }
            if services.config.network.fetchPublicIP, let pub = m.publicIP { Row("Public IP", pub, copyable: true) }
            if !m.netProcesses.isEmpty {
                GroupLabel("Active Apps")
                CompactProcesses(items: m.netProcesses.prefix(4).map { ProcessDisplayItem(id: $0.id, pid: $0.pid, name: $0.name, value: "↓ \(Fmt.rate($0.inRate, bits: bits))  ↑ \(Fmt.rate($0.outRate, bits: bits))") })
            }
        }
    }

    private var sensorsSection: some View {
        let s = services.monitor.shadow.sensors, unit = services.config.tempUnit
        let temps = [s.cpu.map { StatItem("CPU", Fmt.temperature($0, unit: unit)) }, s.gpu.map { StatItem("GPU", Fmt.temperature($0, unit: unit)) },
                     s.ssd.map { StatItem("SSD", Fmt.temperature($0, unit: unit)) }, s.battery.map { StatItem("Battery", Fmt.temperature($0, unit: unit)) }].compactMap { $0 }
        return MetricRow(kind: .sensors, title: "Temperature", value: Fmt.temperature(s.cpu, unit: unit), status: Health.temperature(s.cpu), statusBadge: Health.temperatureWord(s.cpu)) {
            if !temps.isEmpty { StatStrip(items: temps) }
            graph([GraphSeries(values: services.monitor.shadow.sensorCPU.values, color: Palette.cpuUser), GraphSeries(values: services.monitor.shadow.sensorGPU.values, color: Palette.gpu)], max: 110)
            ForEach(s.fans) { Row($0.name, $0.rpm > 0 ? "\(Int($0.rpm)) rpm" : "Silent") }
            if let total = s.systemPower { Row("Power draw", String(format: "%.1f W", total)) }
        }
    }

    private var batterySection: some View {
        let s = services.monitor.shadow.battery
        let primaryStat = s.isCharging && s.timeToFull != nil ? StatItem("Full in", Fmt.minutes(s.timeToFull ?? 0)) : (!s.isPluggedIn ? StatItem("Time left", s.timeToEmpty.map(Fmt.minutes) ?? "—") : StatItem("Power", "Plugged in"))
        let stats = [primaryStat, s.power.map { StatItem($0 >= 0 ? "Charging" : "Using", String(format: "%.1f W", abs($0))) }, s.health.map { StatItem("Health", Fmt.percent($0)) }].compactMap { $0 }
        return MetricRow(kind: .battery, fraction: s.percent, middle: s.stateText, value: Fmt.percent(s.percent),
                         valueSymbol: s.isCharging ? "bolt.fill" : (s.isPluggedIn ? "powerplug.fill" : nil), status: Health.battery(s)) {
            StatStrip(items: stats)
            if let c = s.cycleCount { Row("Charge cycles", "\(c)") }; if let w = s.adapterWatts { Row("Adapter", "\(w) W") }; if s.lowPowerMode { Row("Low Power Mode", "On") }
            if !s.peripherals.isEmpty { GroupLabel("Connected Devices"); ForEach(s.peripherals) { Row($0.name, "\($0.percent)%") } }
            Button("Battery Settings") { MonitorServices.openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension") }.buttonStyle(.link).font(.system(size: 12))
        }
    }

    private var timeSection: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date, clocks = services.config.time.worldClocks.compactMap(TimeZone.init(identifier:))
            MetricRow(kind: .time, middle: now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), value: now.formatted(date: .omitted, time: .shortened)) {
                if !clocks.isEmpty { VStack(spacing: 4) { ForEach(clocks, id: \.identifier) { tz in Row(tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier, TimeFormat.clock(now, in: tz)) } } }
                monthGrid(today: now)
                if services.config.time.showEvents {
                    GroupLabel("Upcoming")
                    if !services.calendar.authorized { Button("Allow Calendar Access") { services.calendar.requestAccess() }.font(.system(size: 12)) }
                    else if services.calendar.events.isEmpty { Text("Nothing scheduled this week").font(.system(size: 12)).foregroundStyle(.secondary) }
                    else {
                        ForEach(services.calendar.events.prefix(5)) { e in
                            let day = Calendar.current.isDateInToday(e.start) ? "Today" : (Calendar.current.isDateInTomorrow(e.start) ? "Tomorrow" : e.start.formatted(.dateTime.weekday(.abbreviated)))
                            let time = e.isAllDay ? "\(day) · All day" : "\(day) · \(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))"
                            HStack(alignment: .top, spacing: 8) {
                                RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 26)
                                VStack(alignment: .leading, spacing: 1) { Text(e.title).font(.system(size: 12)).lineLimit(1); Text(time).font(.system(size: 10)).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func monthGrid(today: Date) -> some View {
        let cal = Calendar.current, base = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
        let month = cal.date(byAdding: .month, value: monthOffset, to: base) ?? base
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30, lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let symbols = Array(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortStandaloneWeekdaySymbols[..<(cal.firstWeekday - 1)])
        let cells: [Int?] = Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }
        return VStack(spacing: 6) {
            HStack {
                Text(month, format: .dateTime.month(.wide).year()).font(.system(size: 12, weight: .semibold)); Spacer()
                Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
                Button { monthOffset = 0 } label: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                Button { monthOffset += 1 } label: { Image(systemName: "chevron.right") }
            }.buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in Text(s).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let isToday = monthOffset == 0 && d == cal.component(.day, from: today)
                        Text("\(d)").font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit()).frame(width: 22, height: 20)
                            .background(Circle().fill(isToday ? Color.accentColor : .clear)).foregroundStyle(isToday ? Color.white : .primary)
                    } else { Text("").frame(width: 22, height: 20) }
                }
            }
        }
    }

    private var weatherSection: some View {
        let unit = services.config.tempUnit, store = services.weather, c = store.current
        let subtitle = c.map { let d = WeatherCode.description($0.code); return store.placeName.isEmpty ? d : "\(d) · \(store.placeName)" } ?? (store.error == nil ? "Loading…" : "Set a location")
        return MetricRow(kind: .weather, middle: subtitle, value: c.map { Fmt.temperature($0.temperature, unit: unit) } ?? "—", valueSymbol: c.map { WeatherCode.symbol($0.code, isDay: $0.isDay) }) {
            if let e = store.error { Text(e).font(.system(size: 12)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true) }
            if let c {
                let dir = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][((Int((c.windDirection + 22.5) / 45) % 8) + 8) % 8]
                let wind = Locale.current.measurementSystem == .us ? String(format: "%.0f mph %@", c.windSpeed * 0.621371, dir) : String(format: "%.0f km/h %@", c.windSpeed, dir)
                StatStrip(items: [StatItem("Feels like", Fmt.temperature(c.apparent, unit: unit))]
                    + (store.daily.first.map { [StatItem("High / Low", "\(Fmt.temperature($0.high, unit: unit)) / \(Fmt.temperature($0.low, unit: unit))"), StatItem("Rain", "\($0.precipitationChance)%")] } ?? [StatItem("Wind", wind)]))
                if !store.hourly.isEmpty {
                    GroupLabel("Next Hours")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) { ForEach(store.hourly) { h in VStack(spacing: 4) { Text(h.time.formatted(.dateTime.hour())).font(.system(size: 10)).foregroundStyle(.secondary); Image(systemName: WeatherCode.symbol(h.code, isDay: h.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16); Text(Fmt.temperature(h.temperature, unit: unit)).font(.system(size: 11, weight: .medium)).monospacedDigit() } } }
                    }
                }
                if !store.daily.isEmpty {
                    GroupLabel("This Week")
                    VStack(spacing: 5) {
                        ForEach(store.daily) { d in
                            HStack(spacing: 8) {
                                Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated))).frame(width: 44, alignment: .leading)
                                Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor).frame(width: 20); Spacer()
                                Text("\(Fmt.temperature(d.high, unit: unit)) / \(Fmt.temperature(d.low, unit: unit))").monospacedDigit().foregroundStyle(.secondary)
                            }.font(.system(size: 12))
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                if let u = store.lastUpdated { Text("Updated \(u.formatted(date: .omitted, time: .shortened))").font(.system(size: 10.5)).foregroundStyle(.tertiary) }
                Spacer(); if store.loading { ProgressView().controlSize(.mini) }
                Button("Refresh") { store.refresh(force: true) }.buttonStyle(.link); Button("Location…") { services.openSettings() }.buttonStyle(.link)
            }.font(.system(size: 11.5))
        }
    }
}
