import SwiftUI
import AppKit
import XCastKit

struct AwakeSettingsView: View {
    let awake: AwakeModule

    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralTab() },
            SettingsPane("Sessions") { SessionsTab() },
            SettingsPane("Triggers") { TriggersTab(awake: awake) },
            SettingsPane("Drive Alive") { DriveAliveTab() },
            SettingsPane("Stats") { StatsTab() },
        ])
        .environmentObject(awake.settings)
        .environmentObject(awake.sessions)
    }
}

struct GeneralTab: View {
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Start a session when XCast launches", isOn: $settings.value.startSessionAtLaunch)
                Text("Launch at login is in XCast’s General settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Icon during a session", selection: $settings.value.iconStyle) {
                    ForEach(IconStyle.allCases) { style in
                        Label(style.label, systemImage: style.activeSymbol).tag(style)
                    }
                }
                Toggle("Show remaining time next to it", isOn: $settings.value.showRemainingTime)
                Toggle("Global shortcut \(AwakeModule.hotKeyCombo.displayString) toggles a session", isOn: $settings.value.hotkeyEnabled)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("While a session runs, XCast’s menu bar icon turns into this icon. Everything else is in XCast’s menu under Keep Awake.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notifications") {
                Toggle("Notify when a session starts", isOn: $settings.value.notifyOnStart)
                Toggle("Notify when a session ends", isOn: $settings.value.notifyOnEnd)
                Picker("Warn before a timed session ends", selection: $settings.value.notifyBeforeEndMinutes) {
                    Text("Off").tag(0)
                    ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) min before").tag($0) }
                }
            }
            Section("Sleep") {
                Toggle("End session when the Mac is put to sleep manually", isOn: $settings.value.endSessionOnSleep)
            }
        }
        .formStyle(.grouped)
    }
}

struct SessionsTab: View {
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>
    @EnvironmentObject var sessions: SessionManager

    var body: some View {
        Form {
            Section("Default Session") {
                Picker("Default duration", selection: $settings.value.defaultDurationMinutes) {
                    Text("Indefinitely").tag(0)
                    ForEach([5, 15, 30, 60, 120, 180, 240, 480], id: \.self) { m in
                        Text(AwakeFormat.duration(Double(m) * 60)).tag(m)
                    }
                }
                Text("Used by “Start Session”, the left-click action, the global shortcut and session-at-launch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Default Session Options") {
                OptionsEditor(options: $settings.value.defaultOptions)
            }
            if let s = sessions.session {
                Section("Current Session") {
                    LabeledContent("Type", value: s.kind.title)
                    LabeledContent("Started", value: AwakeFormat.dateTime(s.started))
                    if let e = s.endDate { LabeledContent("Ends", value: AwakeFormat.dateTime(e)) }
                    Button("End Session") { sessions.end(reason: "You ended the session.", notify: false) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct OptionsEditor: View {
    @Binding var options: SessionOptions

    var body: some View {
        Toggle("Allow display to sleep (keep only the system awake)", isOn: $options.allowDisplaySleep)
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Prevent sleep when the display is closed", isOn: $options.preventClosedDisplaySleep)
            Text("Uses “pmset disablesleep” and asks for your administrator password when the session starts and ends. Watch your Mac’s temperature in a bag.")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Toggle("Move cursor when idle", isOn: $options.moveCursor)
            Spacer()
            Stepper("every \(options.moveCursorMinutes) min", value: $options.moveCursorMinutes, in: 1...60)
                .disabled(!options.moveCursor)
        }
        Toggle("End session when switching to battery power", isOn: $options.endOnBatteryPower)
        HStack {
            Toggle("End session when battery falls to", isOn: $options.batteryThresholdEnabled)
            Spacer()
            Stepper("\(options.batteryThreshold)%", value: $options.batteryThreshold, in: 5...95, step: 5)
                .disabled(!options.batteryThresholdEnabled)
        }
    }
}

struct DriveAliveTab: View {
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>
    @State private var volumes: [URL] = SystemProbe.externalVolumes()

    var body: some View {
        Form {
            Section {
                Toggle("Keep selected drives from sleeping during sessions", isOn: $settings.value.driveAliveEnabled)
                Stepper("Write to drives every \(settings.value.driveAliveIntervalSeconds) seconds",
                        value: $settings.value.driveAliveIntervalSeconds, in: 10...600, step: 10)
                    .disabled(!settings.value.driveAliveEnabled)
                Text("Drive Alive periodically writes a tiny hidden file (.xamphetamine-drivealive) to each selected drive so it doesn't spin down.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if volumes.isEmpty { Text("No external drives are mounted.").foregroundStyle(.secondary) }
                ForEach(volumes, id: \.self) { url in
                    Toggle(isOn: Binding(
                        get: { settings.value.driveAliveVolumes.contains(url.path) },
                        set: { on in
                            if on {
                                if !settings.value.driveAliveVolumes.contains(url.path) {
                                    settings.value.driveAliveVolumes.append(url.path)
                                }
                            } else {
                                settings.value.driveAliveVolumes.removeAll { $0 == url.path }
                            }
                        })) {
                        Label(FileManager.default.displayName(atPath: url.path), systemImage: "externaldrive")
                    }
                    .disabled(!settings.value.driveAliveEnabled)
                }
            } header: {
                HStack {
                    Text("Drives")
                    Spacer()
                    Button("Refresh") { volumes = SystemProbe.externalVolumes() }.controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct StatsTab: View {
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>

    var body: some View {
        Form {
            Section("Since \(settings.value.stats.since.formatted(date: .long, time: .omitted))") {
                LabeledContent("Sessions started", value: "\(settings.value.stats.sessions)")
                LabeledContent("Total time awake", value: AwakeFormat.duration(settings.value.stats.totalSeconds))
                LabeledContent("Longest session", value: AwakeFormat.duration(settings.value.stats.longestSeconds))
                LabeledContent("Average session", value: settings.value.stats.averageSeconds.map(AwakeFormat.duration) ?? "—")
            }
            Section {
                Button("Reset Statistics", role: .destructive) { settings.value.stats = AwakeStats() }
            }
        }
        .formStyle(.grouped)
    }
}
