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
                Text("Choose which sections appear in the dashboard and reorder them. Click a section in the dashboard to show its details.")
                    .font(.caption).foregroundStyle(.secondary)
                let order = normalizedOrder
                ForEach(Array(order.enumerated()), id: \.element.id) { index, k in
                    HStack(spacing: 8) {
                        Label(k.title, systemImage: k.symbol)
                        Spacer()
                        HStack(spacing: 2) {
                            Button {
                                moveSection(from: index, offset: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .frame(width: 20, height: 18)
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .help("Move Up")
                            Button {
                                moveSection(from: index, offset: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 20, height: 18)
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == order.count - 1)
                            .help("Move Down")
                        }
                        .foregroundStyle(.secondary)
                        Toggle("Show \(k.title)", isOn: Binding(
                            get: { settings.value.isEnabled(k) },
                            set: { settings.value = settings.value.setEnabled(k, $0) }
                        ))
                        .labelsHidden()
                        .disabled(k == .battery && !BatteryReader.hasBattery)
                    }
                }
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

    private func moveSection(from index: Int, offset: Int) {
        var order = normalizedOrder
        let target = index + offset
        guard order.indices.contains(index), order.indices.contains(target) else { return }
        order.swapAt(index, target)
        settings.value.order = order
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
                    .disabled(!settings.value.weather.enabled)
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
                    let metrics = settings.value.menuBar.metrics
                    if metrics.isEmpty {
                        Text("Nothing — only the icon is shown.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(metrics.enumerated()), id: \.element.id) { index, m in
                            HStack(spacing: 8) {
                                Label(m.title, systemImage: m.module.symbol)
                                Spacer()
                                HStack(spacing: 2) {
                                    Button {
                                        moveMetric(from: index, offset: -1)
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .frame(width: 20, height: 18)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(index == 0)
                                    .help("Move Up")
                                    Button {
                                        moveMetric(from: index, offset: 1)
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .frame(width: 20, height: 18)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(index == metrics.count - 1)
                                    .help("Move Down")
                                }
                                .foregroundStyle(.secondary)
                                Button {
                                    settings.value.menuBar.metrics.removeAll { $0 == m }
                                } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                                    .buttonStyle(.borderless)
                                    .help("Remove")
                            }
                        }
                    }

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

    private func moveMetric(from index: Int, offset: Int) {
        let target = index + offset
        guard settings.value.menuBar.metrics.indices.contains(index),
              settings.value.menuBar.metrics.indices.contains(target) else { return }
        settings.value.menuBar.metrics.swapAt(index, target)
    }
}
