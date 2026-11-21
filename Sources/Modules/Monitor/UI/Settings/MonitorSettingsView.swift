import SwiftUI
import XCastKit

struct MonitorSettingsView: View {
    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralSettings() },
            SettingsPane("Menu Bar") { MenuBarSettings() },
            SettingsPane("Details") { DetailSettings() },
            SettingsPane("Time & Weather") { TimeWeatherSettings() },
            SettingsPane("Notifications") { AlertSettings() },
        ])
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        Form {
            Section("Display") {
                Picker("Update every", selection: $settings.value.interval) {
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("3 seconds").tag(3.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
                Picker("Temperature unit", selection: $settings.value.tempUnit) {
                    ForEach(TempUnit.allCases) { Text($0.label).tag($0) }
                }
            }
            Section("Dashboard Sections") {
                Text("Choose which sections appear in the dashboard and drag to reorder them. Click a section in the dashboard to show its details.")
                    .font(.caption).foregroundStyle(.secondary)
                List {
                    ForEach(normalizedOrder) { k in
                        HStack {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                            Label(k.title, systemImage: k.symbol)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { settings.value.isEnabled(k) },
                                set: { settings.value = settings.value.setEnabled(k, $0) }
                            ))
                            .labelsHidden()
                            .disabled(k == .battery && !BatteryReader.hasBattery)
                        }
                    }
                    .onMove { from, to in
                        var o = normalizedOrder
                        o.move(fromOffsets: from, toOffset: to)
                        settings.value.order = o
                    }
                }
                .frame(height: 300)
                if !BatteryReader.hasBattery {
                    Text("This Mac has no battery.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Reset All System Monitor Settings…", role: .destructive) { settings.reset() }
            }
        }
        .formStyle(.grouped)
    }

    private var normalizedOrder: [ModuleKind] {
        var seen = Set<ModuleKind>()
        return (settings.value.order + ModuleKind.allCases).filter { seen.insert($0).inserted }
    }
}

struct DetailSettings: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        Form {
            Section {
                Picker("Volume shown in the dashboard and menu bar", selection: $settings.value.disk.volumePath) {
                    Text("Startup Disk").tag(String?.none)
                    ForEach(services.monitor.disk.sample.volumes.filter { !$0.isRoot }) { v in
                        Text(v.name).tag(Optional(v.path))
                    }
                }
            } header: {
                Label(ModuleKind.disk.title, systemImage: ModuleKind.disk.symbol)
            }
            Section {
                Toggle("Show rates in bits (Mbps)", isOn: $settings.value.network.useBits)
                Toggle("Look up public IP address (via api.ipify.org)", isOn: $settings.value.network.fetchPublicIP)
                TextField("Ping host", text: $settings.value.network.pingHost)
            } header: {
                Label(ModuleKind.network.title, systemImage: ModuleKind.network.symbol)
            } footer: {
                Text("The Wi-Fi network name needs Location access (a macOS requirement).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("Fan control requires a privileged helper and is not supported; fan speeds are read-only.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Label(ModuleKind.sensors.title, systemImage: ModuleKind.sensors.symbol)
            }
        }
        .formStyle(.grouped)
    }
}

struct TimeWeatherSettings: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var settings: MonitorConfig
    @EnvironmentObject var calendar: CalendarStore

    var body: some View {
        Form {
            Section("Menu Bar Clock Format") {
                TextField("Format", text: $settings.value.time.format)
                Text("Preview: \(TimeFormat.string(Date(), format: settings.value.time.format))")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    ForEach(["h:mm", "h:mm a", "EEE h:mm a", "HH:mm:ss", "d MMM HH:mm"], id: \.self) { f in
                        Button(f) { settings.value.time.format = f }.controlSize(.small)
                    }
                }
                Text("Used when \"Clock\" is added on the Menu Bar tab. EEE = weekday, d = day, MMM = month, h/HH = hour, mm = minute, ss = second, a = AM/PM.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("World Clocks") { WorldClockEditor() }
            Section("Calendar") {
                Toggle("Show upcoming calendar events", isOn: $settings.value.time.showEvents)
                    .onChange(of: settings.value.time.showEvents) { _, on in
                        if on && !services.calendar.authorized { services.calendar.requestAccess() }
                        if on { services.calendar.reload() }
                    }
                if settings.value.time.showEvents && !calendar.authorized {
                    HStack {
                        Text("XCast needs access to your calendars to show events.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Permissions…") { services.context.host.openPermissions() }.controlSize(.small)
                    }
                }
            }
            Section("Weather") {
                Toggle("Show Weather in the dashboard", isOn: Binding(
                    get: { settings.value.weather.enabled },
                    set: { settings.value = settings.value.setEnabled(.weather, $0) }
                ))
                WeatherLocationEditor()
            }
        }
        .formStyle(.grouped)
    }
}

struct MenuBarPreview: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var settings: MonitorConfig
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let _ = settings.value.menuBar
            let img = MenuBarRenderer.image(for: services.renderer.content(), height: 22)
            Image(nsImage: img).renderingMode(img.isTemplate ? .template : .original).foregroundStyle(.primary)
        }
    }
}

struct MenuBarSettings: View {
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        Form {
            Section {
                Toggle("Show stats in the menu bar", isOn: $settings.value.statusItem)
            } footer: {
                Text("The stats appear in XCast’s menu bar item while nothing more important (a recording, focus session or keep-awake session) is running. Open the dashboard from XCast’s menu or by searching “System Monitor” in the launcher.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Group {
                Section {
                    HStack {
                        Spacer()
                        MenuBarPreview()
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                        Spacer()
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("System Monitor uses a single menu bar item. Pick what it shows; click it for everything else.")
                        .font(.callout)
                }

                Section("Appearance") {
                    Toggle("Show icon", isOn: $settings.value.menuBar.showIcon)
                    Picker("Style", selection: $settings.value.menuBar.style) {
                        ForEach(MenuBarStyle.allCases) { Text($0.label).tag($0) }
                    }
                }

                Section("Shown in the Menu Bar") {
                    if settings.value.menuBar.metrics.isEmpty {
                        Text("Nothing — only the icon is shown.").foregroundStyle(.secondary)
                    }
                    List {
                        ForEach(settings.value.menuBar.metrics) { m in
                            HStack {
                                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                                Label(m.title, systemImage: m.module.symbol)
                                Spacer()
                                Button {
                                    settings.value.menuBar.metrics.removeAll { $0 == m }
                                } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                                    .buttonStyle(.borderless)
                                    .help("Remove")
                            }
                        }
                        .onMove { from, to in settings.value.menuBar.metrics.move(fromOffsets: from, toOffset: to) }
                    }
                    .frame(height: CGFloat(max(1, settings.value.menuBar.metrics.count)) * 30 + 8)

                    let available = MenuMetric.allCases.filter { m in
                        !settings.value.menuBar.metrics.contains(m) && (m != .battery || BatteryReader.hasBattery)
                    }
                    Menu {
                        ForEach(available) { m in
                            Button(m.title) { settings.value.menuBar.metrics.append(m) }
                        }
                    } label: { Label("Add Metric", systemImage: "plus") }
                        .disabled(available.isEmpty)
                        .fixedSize()
                    Text("Tip: keep it to two or three metrics for a slim menu bar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!settings.value.statusItem)
        }
        .formStyle(.grouped)
    }
}

struct WorldClockEditor: View {
    @EnvironmentObject var settings: MonitorConfig
    @State private var query = ""

    var body: some View {
        ForEach(settings.value.time.worldClocks, id: \.self) { id in
            HStack {
                Text(id.replacingOccurrences(of: "_", with: " "))
                Spacer()
                Button { settings.value.time.worldClocks.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
            }
        }
        TextField("Add time zone (e.g. Paris, Sydney)", text: $query)
        let matches = query.count < 2 ? [] : TimeZone.knownTimeZoneIdentifiers
            .filter { $0.localizedCaseInsensitiveContains(query.replacingOccurrences(of: " ", with: "_")) }
            .prefix(6)
        ForEach(Array(matches), id: \.self) { id in
            Button {
                if !settings.value.time.worldClocks.contains(id) { settings.value.time.worldClocks.append(id) }
                query = ""
            } label: { Label(id.replacingOccurrences(of: "_", with: " "), systemImage: "plus") }
                .buttonStyle(.borderless)
        }
    }
}

struct WeatherLocationEditor: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var settings: MonitorConfig
    @State private var query = ""
    @State private var results: [WeatherLocation] = []
    @State private var searching = false

    var body: some View {
        Toggle("Use my current location", isOn: $settings.value.weather.useCurrentLocation)
        if !settings.value.weather.useCurrentLocation {
            if let l = settings.value.weather.location {
                LabeledContent("Selected", value: l.displayName)
            }
            HStack {
                TextField("Search for a city", text: $query).onSubmit(search)
                Button("Search", action: search).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                if searching { ProgressView().controlSize(.small) }
            }
            ForEach(results) { r in
                Button {
                    settings.value.weather.location = r
                    results = []
                    query = ""
                } label: { Label(r.displayName, systemImage: "mappin.and.ellipse") }
                    .buttonStyle(.borderless)
            }
        }
        if settings.value.weather.useCurrentLocation && services.location.status == .denied {
            HStack {
                Text("Location access is off for XCast.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Permissions…") { services.context.host.openPermissions() }.controlSize(.small)
            }
        }
        Text("Weather data from Open-Meteo.com. Only the chosen coordinates are sent.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        Task {
            let r = await WeatherStore.search(q)
            await MainActor.run { results = r; searching = false }
        }
    }
}

struct AlertSettings: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        Form {
            Section {
                Text("System Monitor posts a notification when a threshold is crossed (at most once every 15 minutes per alert).")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Send Test Notification") {
                    services.alerts.requestAuthorization()
                    services.alerts.send(title: "System Monitor", body: "Notifications are working.")
                }
            }
            Section("CPU") {
                Toggle("Alert when CPU usage stays above", isOn: $settings.value.alerts.cpuEnabled)
                slider($settings.value.alerts.cpuThreshold, 50...100, "%")
            }
            Section("Memory") {
                Toggle("Alert when memory usage is above", isOn: $settings.value.alerts.memoryEnabled)
                slider($settings.value.alerts.memoryThreshold, 50...100, "%")
            }
            Section("Temperature") {
                Toggle("Alert when CPU temperature is above", isOn: $settings.value.alerts.tempEnabled)
                slider($settings.value.alerts.tempThreshold, 60...110, "°C")
            }
            Section("Battery") {
                Toggle("Alert when battery drops below", isOn: $settings.value.alerts.batteryLowEnabled)
                slider($settings.value.alerts.batteryLowThreshold, 5...50, "%")
                Toggle("Alert when fully charged", isOn: $settings.value.alerts.batteryFullEnabled)
            }
            Section("Disk") {
                Toggle("Alert when startup disk free space is below", isOn: $settings.value.alerts.diskEnabled)
                slider($settings.value.alerts.diskFreeThresholdGB, 1...100, " GB")
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.value.alerts) { _, _ in services.alerts.requestAuthorization() }
    }

    private func slider(_ value: Binding<Double>, _ range: ClosedRange<Double>, _ suffix: String) -> some View {
        HStack {
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue))\(suffix)").monospacedDigit().frame(width: 56, alignment: .trailing)
        }
    }
}
