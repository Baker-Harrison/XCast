import SwiftUI
import XCastKit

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
                    .disabled(!settings.value.alerts.cpuEnabled)
            }
            Section("Memory") {
                Toggle("Alert when memory usage is above", isOn: $settings.value.alerts.memoryEnabled)
                slider($settings.value.alerts.memoryThreshold, 50...100, "%")
                    .disabled(!settings.value.alerts.memoryEnabled)
            }
            Section("Temperature") {
                Toggle("Alert when CPU temperature is above", isOn: $settings.value.alerts.tempEnabled)
                slider($settings.value.alerts.tempThreshold, 60...110, "°C")
                    .disabled(!settings.value.alerts.tempEnabled)
            }
            if BatteryReader.hasBattery {
                Section("Battery") {
                    Toggle("Alert when battery drops below", isOn: $settings.value.alerts.batteryLowEnabled)
                    slider($settings.value.alerts.batteryLowThreshold, 5...50, "%")
                        .disabled(!settings.value.alerts.batteryLowEnabled)
                    Toggle("Alert when fully charged", isOn: $settings.value.alerts.batteryFullEnabled)
                }
            }
            Section("Disk") {
                Toggle("Alert when startup disk free space is below", isOn: $settings.value.alerts.diskEnabled)
                slider($settings.value.alerts.diskFreeThresholdGB, 1...100, " GB")
                    .disabled(!settings.value.alerts.diskEnabled)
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
