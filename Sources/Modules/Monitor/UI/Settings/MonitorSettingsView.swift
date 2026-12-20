import SwiftUI
import XCastKit

struct MonitorSettingsView: View {
    @Environment(MonitorServices.self) private var services
    @State private var clockQuery = ""
    @State private var cityQuery = ""
    @State private var cityResults: [WeatherLocation] = []
    @State private var searching = false

    var body: some View {
        SettingsTabs([SettingsPane("General") { generalPane }, SettingsPane("Menu Bar") { menuBarPane }, SettingsPane("Details") { detailPane },
                      SettingsPane("Time & Weather") { timeWeatherPane }, SettingsPane("Notifications") { alertPane }])
    }

    private func reorder<T>(_ list: Binding<[T]>, index: Int) -> some View {
        HStack(spacing: 2) {
            Button { list.wrappedValue.swapAt(index, index - 1) } label: { Image(systemName: "chevron.up").frame(width: 20, height: 18) }.buttonStyle(.borderless).disabled(index == 0).help("Move Up")
            Button { list.wrappedValue.swapAt(index, index + 1) } label: { Image(systemName: "chevron.down").frame(width: 20, height: 18) }.buttonStyle(.borderless).disabled(index >= list.wrappedValue.count - 1).help("Move Down")
        }.foregroundStyle(.secondary)
    }

    private func permissionPrompt(_ text: String) -> some View {
        HStack { Text(text).font(.caption).foregroundStyle(.secondary); Spacer(); Button("Permissions…") { services.context.host.openPermissions() }.controlSize(.small) }
    }

    private var generalPane: some View {
        @Bindable var services = services
        let orderBinding = Binding(get: { services.config.orderedModules }, set: { services.config.order = $0 })
        return Form {
            Section("Display") {
                Picker("Update every", selection: $services.config.interval) { ForEach([1.0, 2, 3, 5, 10], id: \.self) { Text("\(Int($0)) second\($0 == 1 ? "" : "s")").tag($0) } }
                Picker("Temperature unit", selection: $services.config.tempUnit) { ForEach(TempUnit.allCases) { Text($0.label).tag($0) } }
            }
            Section("Dashboard Sections") {
                Text("Choose which sections appear in the dashboard and reorder them.").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(orderBinding.wrappedValue.enumerated()), id: \.element.id) { index, k in
                    HStack(spacing: 8) {
                        Label(k.title, systemImage: k.symbol); Spacer(); reorder(orderBinding, index: index)
                        Toggle("Show \(k.title)", isOn: Binding(get: { services.config.isEnabled(k) }, set: { services.config = services.config.setEnabled(k, $0) })).labelsHidden().disabled(k == .battery && !BatteryReader.hasBattery)
                    }
                }
                if !BatteryReader.hasBattery { Text("This Mac has no battery.").font(.caption).foregroundStyle(.secondary) }
            }
            Section { Button("Reset All System Monitor Settings…", role: .destructive) { services.settings.reset() } }
        }.formStyle(.grouped)
    }

    private var menuBarPane: some View {
        @Bindable var services = services
        let metrics = services.config.menuBar.metrics, available = MenuMetric.allCases.filter { !metrics.contains($0) && ($0 != .battery || BatteryReader.hasBattery) }
        return Form {
            Section("Menu Bar") { Toggle("Show stats in menu bar", isOn: $services.config.statusItem) }
            Group {
                Section("Preview") {
                    HStack {
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 2)) { _ in
                            let _ = services.config.menuBar; let img = MenuBarRenderer.image(for: services.renderer.content(), height: 22)
                            Image(nsImage: img).renderingMode(img.isTemplate ? .template : .original).foregroundStyle(.primary)
                        }.padding(.horizontal, 10).frame(height: 24).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
                        Spacer()
                    }.padding(.vertical, 6)
                }
                Section("Appearance") {
                    Toggle("Show icon", isOn: $services.config.menuBar.showIcon)
                    Picker("Style", selection: $services.config.menuBar.style) { ForEach(MenuBarStyle.allCases) { Text($0.label).tag($0) } }
                }
                Section("Shown in the Menu Bar") {
                    if metrics.isEmpty { Text("Nothing — only the icon is shown.").foregroundStyle(.secondary) }
                    else {
                        ForEach(Array(metrics.enumerated()), id: \.element.id) { index, m in
                            HStack(spacing: 8) {
                                Label(m.title, systemImage: m.module.symbol); Spacer(); reorder($services.config.menuBar.metrics, index: index)
                                Button { services.config.menuBar.metrics.removeAll { $0 == m } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.borderless).help("Remove")
                            }
                        }
                    }
                    Menu { ForEach(available) { m in Button(m.title) { services.config.menuBar.metrics.append(m) } } } label: { Label("Add Metric", systemImage: "plus") }.disabled(available.isEmpty).fixedSize()
                    Text("Tip: keep it to two or three metrics for a slim menu bar.").font(.caption).foregroundStyle(.secondary)
                }
            }.disabled(!services.config.statusItem)
        }.formStyle(.grouped)
    }

    private var detailPane: some View {
        @Bindable var services = services
        return Form {
            Section {
                Picker("Volume shown in the dashboard and menu bar", selection: $services.config.disk.volumePath) {
                    Text("Startup Disk").tag(String?.none)
                    ForEach(services.monitor.shadow.disk.volumes.filter { !$0.isRoot }) { Text($0.name).tag(Optional($0.path)) }
                }
            } header: { Label(ModuleKind.disk.title, systemImage: ModuleKind.disk.symbol) }
            Section {
                Toggle("Show rates in bits (Mbps)", isOn: $services.config.network.useBits)
                Toggle("Look up public IP address (via api.ipify.org)", isOn: $services.config.network.fetchPublicIP)
                TextField("Ping host", text: $services.config.network.pingHost)
            } header: { Label(ModuleKind.network.title, systemImage: ModuleKind.network.symbol) } footer: { Text("The Wi-Fi network name needs Location access (a macOS requirement).").font(.caption).foregroundStyle(.secondary) }
            Section { Text("Fan control requires a privileged helper and is not supported; fan speeds are read-only.").font(.caption).foregroundStyle(.secondary) } header: { Label(ModuleKind.sensors.title, systemImage: ModuleKind.sensors.symbol) }
        }.formStyle(.grouped)
    }

    private var timeWeatherPane: some View {
        @Bindable var services = services
        let tzMatches = clockQuery.count < 2 ? [] : Array(TimeZone.knownTimeZoneIdentifiers.filter { $0.localizedCaseInsensitiveContains(clockQuery.replacingOccurrences(of: " ", with: "_")) }.prefix(6))
        return Form {
            Section("Menu Bar Clock Format") {
                TextField("Format", text: $services.config.time.format)
                Text("Preview: \(TimeFormat.string(Date(), format: services.config.time.format))").font(.caption).foregroundStyle(.secondary)
                HStack { ForEach(["h:mm", "h:mm a", "EEE h:mm a", "HH:mm:ss", "d MMM HH:mm"], id: \.self) { f in Button(f) { services.config.time.format = f }.controlSize(.small) } }
                Text("Used when \"Clock\" is added on the Menu Bar tab. EEE = weekday, d = day, MMM = month, h/HH = hour, mm = minute, ss = second, a = AM/PM.").font(.caption).foregroundStyle(.secondary)
            }
            Section("World Clocks") {
                ForEach(services.config.time.worldClocks, id: \.self) { id in HStack { Text(id.replacingOccurrences(of: "_", with: " ")); Spacer(); Button { services.config.time.worldClocks.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless) } }
                TextField("Add time zone (e.g. Paris, Sydney)", text: $clockQuery)
                ForEach(tzMatches, id: \.self) { id in Button { if !services.config.time.worldClocks.contains(id) { services.config.time.worldClocks.append(id) }; clockQuery = "" } label: { Label(id.replacingOccurrences(of: "_", with: " "), systemImage: "plus") }.buttonStyle(.borderless) }
            }
            Section("Calendar") {
                Toggle("Show upcoming calendar events", isOn: $services.config.time.showEvents).onChange(of: services.config.time.showEvents) { _, on in if on && !services.calendar.authorized { services.calendar.requestAccess() }; if on { services.calendar.reload() } }
                if services.config.time.showEvents && !services.calendar.authorized { permissionPrompt("XCast needs access to your calendars to show events.") }
            }
            Section("Weather") {
                Toggle("Show Weather in the dashboard", isOn: Binding(get: { services.config.weather.enabled }, set: { services.config = services.config.setEnabled(.weather, $0) }))
                Group {
                    Toggle("Use my current location", isOn: $services.config.weather.useCurrentLocation)
                    if !services.config.weather.useCurrentLocation {
                        if let l = services.config.weather.location { LabeledContent("Selected", value: l.displayName) }
                        HStack {
                            TextField("Search for a city", text: $cityQuery).onSubmit(searchCity)
                            Button("Search", action: searchCity).disabled(cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                            if searching { ProgressView().controlSize(.small) }
                        }
                        ForEach(cityResults) { r in Button { services.config.weather.location = r; cityResults = []; cityQuery = "" } label: { Label(r.displayName, systemImage: "mappin.and.ellipse") }.buttonStyle(.borderless) }
                    }
                    if services.config.weather.useCurrentLocation && services.location.status == .denied { permissionPrompt("Location access is off for XCast.") }
                    Text("Weather data from Open-Meteo.com. Only the chosen coordinates are sent.").font(.caption).foregroundStyle(.secondary)
                }.disabled(!services.config.weather.enabled)
            }
        }.formStyle(.grouped)
    }

    private func searchCity() {
        let q = cityQuery.trimmingCharacters(in: .whitespaces); guard !q.isEmpty else { return }
        searching = true; Task { cityResults = await WeatherStore.search(q); searching = false }
    }

    private var alertPane: some View {
        @Bindable var services = services
        let rows: [(String, String, WritableKeyPath<AlertsConfig, Bool>, WritableKeyPath<AlertsConfig, Double>, ClosedRange<Double>, String)] = [
            ("CPU", "Alert when CPU usage stays above", \.cpuEnabled, \.cpuThreshold, 50...100, "%"),
            ("Memory", "Alert when memory usage is above", \.memoryEnabled, \.memoryThreshold, 50...100, "%"),
            ("Temperature", "Alert when CPU temperature is above", \.tempEnabled, \.tempThreshold, 60...110, "°C"),
            ("Disk", "Alert when startup disk free space is below", \.diskEnabled, \.diskFreeThresholdGB, 1...100, " GB"),
        ]
        func slider(_ value: Binding<Double>, _ range: ClosedRange<Double>, _ suffix: String) -> some View {
            HStack { Slider(value: value, in: range, step: 1); Text("\(Int(value.wrappedValue))\(suffix)").monospacedDigit().frame(width: 56, alignment: .trailing) }
        }
        return Form {
            Section {
                Text("System Monitor posts a notification when a threshold is crossed (at most once every 15 minutes per alert).").font(.caption).foregroundStyle(.secondary)
                Button("Send Test Notification") { services.alerts.requestAuthorization(); services.alerts.send(title: "System Monitor", body: "Notifications are working.") }
            }
            ForEach(rows, id: \.0) { title, toggle, enPath, valPath, range, suffix in
                Section(title) {
                    Toggle(toggle, isOn: Binding(get: { services.config.alerts[keyPath: enPath] }, set: { services.config.alerts[keyPath: enPath] = $0 }))
                    slider(Binding(get: { services.config.alerts[keyPath: valPath] }, set: { services.config.alerts[keyPath: valPath] = $0 }), range, suffix).disabled(!services.config.alerts[keyPath: enPath])
                }
            }
            if BatteryReader.hasBattery {
                Section("Battery") {
                    Toggle("Alert when battery drops below", isOn: $services.config.alerts.batteryLowEnabled)
                    slider($services.config.alerts.batteryLowThreshold, 5...50, "%").disabled(!services.config.alerts.batteryLowEnabled)
                    Toggle("Alert when fully charged", isOn: $services.config.alerts.batteryFullEnabled)
                }
            }
        }.formStyle(.grouped).onChange(of: services.config.alerts) { _, _ in services.alerts.requestAuthorization() }
    }
}
