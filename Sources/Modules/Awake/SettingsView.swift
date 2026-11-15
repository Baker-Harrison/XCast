import SwiftUI
import AppKit
import XCastKit

/// Keep Awake's page in XCast Settings.
struct AwakeSettingsView: View {
    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralTab() },
            SettingsPane("Sessions") { SessionsTab() },
            SettingsPane("Triggers") { TriggersTab() },
            SettingsPane("Drive Alive") { DriveAliveTab() },
            SettingsPane("Stats") { StatsTab() },
        ])
        .environmentObject(Settings.shared)
        .environmentObject(SessionManager.shared)
    }
}

// MARK: - General

struct GeneralTab: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Start a session when XCast launches", isOn: $settings.prefs.startSessionAtLaunch)
                Text("Launch at login is in XCast’s General settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Menu Bar") {
                Picker("Show a separate menu bar icon", selection: $settings.prefs.menuBarIcon) {
                    ForEach(MenuBarIconMode.allCases) { Text($0.label).tag($0) }
                }
                Text("Keep Awake is always in XCast’s menu bar menu and in the launcher.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Left-click on menu bar icon", selection: $settings.prefs.leftClickAction) {
                    ForEach(LeftClickAction.allCases) { Text($0.label).tag($0) }
                }
                Picker("Icon", selection: $settings.prefs.iconStyle) {
                    ForEach(IconStyle.allCases) { style in
                        Label(style.label, systemImage: style.activeSymbol).tag(style)
                    }
                }
                Toggle("Show remaining time in menu bar", isOn: $settings.prefs.showRemainingTime)
                Toggle("Global shortcut \(AwakeHotKey.displayString) toggles a session", isOn: $settings.prefs.hotkeyEnabled)
            }
            Section("Notifications") {
                Toggle("Notify when a session starts", isOn: $settings.prefs.notifyOnStart)
                Toggle("Notify when a session ends", isOn: $settings.prefs.notifyOnEnd)
                Picker("Warn before a timed session ends", selection: $settings.prefs.notifyBeforeEndMinutes) {
                    Text("Off").tag(0)
                    ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) min before").tag($0) }
                }
            }
            Section("Sleep") {
                Toggle("End session when the Mac is put to sleep manually", isOn: $settings.prefs.endSessionOnSleep)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Sessions

struct SessionsTab: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var sessions: SessionManager

    var body: some View {
        Form {
            Section("Default Session") {
                Picker("Default duration", selection: $settings.prefs.defaultDurationMinutes) {
                    Text("Indefinitely").tag(0)
                    ForEach([5, 15, 30, 60, 120, 180, 240, 480], id: \.self) { m in
                        Text(Fmt.duration(Double(m) * 60)).tag(m)
                    }
                }
                Text("Used by “Start Session”, the left-click action, the global shortcut and session-at-launch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Default Session Options") {
                OptionsEditor(options: $settings.prefs.defaultOptions)
            }
            if let s = sessions.session {
                Section("Current Session") {
                    LabeledContent("Type", value: s.kind.title)
                    LabeledContent("Started", value: Fmt.dateTime(s.started))
                    if let e = s.endDate { LabeledContent("Ends", value: Fmt.dateTime(e)) }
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

// MARK: - Triggers

struct TriggersTab: View {
    @EnvironmentObject var settings: Settings
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Toggle("Enable Triggers", isOn: $settings.prefs.triggersEnabled)
                    .toggleStyle(.switch)
                    .onChange(of: settings.prefs.triggersEnabled) { TriggerEngine.shared.evaluate() }
                Spacer()
                Text("Triggers start a session automatically while all of their conditions are met.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach($settings.prefs.triggers) { $t in
                            HStack {
                                Toggle("", isOn: $t.enabled).labelsHidden()
                                Text(t.name.isEmpty ? "Untitled" : t.name)
                            }
                            .tag(t.id)
                        }
                        .onMove { settings.prefs.triggers.move(fromOffsets: $0, toOffset: $1) }
                    }
                    Divider()
                    HStack(spacing: 0) {
                        Button { addTrigger() } label: { Image(systemName: "plus").frame(width: 24, height: 20) }
                        Button { removeSelected() } label: { Image(systemName: "minus").frame(width: 24, height: 20) }
                            .disabled(selection == nil)
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .padding(4)
                }
                .frame(minWidth: 180, maxWidth: 220)

                Group {
                    if let idx = settings.prefs.triggers.firstIndex(where: { $0.id == selection }) {
                        TriggerDetail(trigger: $settings.prefs.triggers[idx])
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.automatic").font(.largeTitle).foregroundStyle(.secondary)
                            Text(settings.prefs.triggers.isEmpty ? "Click + to create a trigger." : "Select a trigger.")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onDisappear { TriggerEngine.shared.evaluate() }
    }

    private func addTrigger() {
        let t = Trigger(name: "Trigger \(settings.prefs.triggers.count + 1)")
        settings.prefs.triggers.append(t)
        selection = t.id
    }

    private func removeSelected() {
        guard let id = selection else { return }
        selection = nil
        DispatchQueue.main.async {
            settings.prefs.triggers.removeAll { $0.id == id }
            TriggerEngine.shared.evaluate()
        }
    }
}

struct TriggerDetail: View {
    @Binding var trigger: Trigger

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $trigger.name)
                Toggle("Enabled", isOn: $trigger.enabled)
                TimelineView(.periodic(from: .now, by: 3)) { _ in
                    let met = trigger.matches(ProbeContext())
                    Label(met ? "All conditions are currently met" : "Conditions are not currently met",
                          systemImage: met ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(met ? .green : .secondary)
                }
            }
            Section("Conditions — all must be met") {
                ForEach($trigger.conditions) { $c in
                    ConditionRow(condition: $c) {
                        let id = c.id
                        DispatchQueue.main.async { trigger.conditions.removeAll { $0.id == id } }
                    }
                }
                Menu {
                    ForEach(ConditionType.allCases) { type in
                        Button { trigger.conditions.append(TriggerCondition(type: type)) } label: {
                            Label(type.label, systemImage: type.symbol)
                        }
                    }
                } label: { Label("Add Condition", systemImage: "plus") }
                .fixedSize()
            }
            Section("Session Options") {
                OptionsEditor(options: $trigger.options)
            }
        }
        .formStyle(.grouped)
        .onChange(of: trigger) { TriggerEngine.shared.evaluate() }
    }
}

struct ConditionRow: View {
    @Binding var condition: TriggerCondition
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: condition.type.symbol).frame(width: 20)
                Picker("", selection: $condition.type) {
                    ForEach(ConditionType.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Toggle("Invert", isOn: $condition.negate)
                    .help("Match when this condition is NOT met")
                Spacer()
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            details.padding(.leading, 28)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var details: some View {
        switch condition.type {
        case .appRunning:
            HStack {
                TextField("Bundle identifier", text: $condition.text, prompt: Text("com.apple.Safari"))
                Menu("Choose") {
                    ForEach(SystemProbe.userApps(), id: \.processIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "?") { condition.text = app.bundleIdentifier ?? "" }
                    }
                }
                .fixedSize()
            }
            if let name = SystemProbe.appName(forBundleID: condition.text) {
                Text(name).font(.caption).foregroundStyle(.secondary)
            }
        case .batteryAbove:
            Stepper("Above \(condition.number)%", value: $condition.number, in: 0...100, step: 5)
        case .schedule:
            HStack {
                DatePicker("From", selection: timeBinding($condition.startMinutes), displayedComponents: .hourAndMinute)
                DatePicker("to", selection: timeBinding($condition.endMinutes), displayedComponents: .hourAndMinute)
            }
            .fixedSize()
            HStack(spacing: 4) {
                let symbols = Calendar.current.veryShortWeekdaySymbols
                ForEach(1...7, id: \.self) { day in
                    let on = condition.weekdays.contains(day)
                    Button(symbols[day - 1]) {
                        if on { condition.weekdays.remove(day) } else { condition.weekdays.insert(day) }
                    }
                    .buttonStyle(.bordered)
                    .tint(on ? .accentColor : .secondary)
                    .opacity(on ? 1 : 0.5)
                }
            }
        case .wifi:
            HStack {
                TextField("Network name (SSID)", text: $condition.text)
                Button("Use Current") { condition.text = SystemProbe.currentSSID() ?? condition.text }
            }
            if !LocationPermission.shared.isAuthorized {
                HStack {
                    Text("macOS requires Location access to read Wi-Fi names.").font(.caption).foregroundStyle(.secondary)
                    Button("Grant Access") { LocationPermission.shared.request() }.controlSize(.small)
                }
            }
        case .usbDevice:
            HStack {
                TextField("Device name contains", text: $condition.text)
                Menu("Choose") {
                    ForEach(SystemProbe.usbDeviceNames(), id: \.self) { name in
                        Button(name) { condition.text = name }
                    }
                }
                .fixedSize()
            }
        case .powerAdapter, .externalDisplay, .audioPlaying:
            EmptyView()
        }
    }

    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes.wrappedValue) * 60) },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }
}

// MARK: - Drive Alive

struct DriveAliveTab: View {
    @EnvironmentObject var settings: Settings
    @State private var volumes: [URL] = SystemProbe.externalVolumes()

    var body: some View {
        Form {
            Section {
                Toggle("Keep selected drives from sleeping during sessions", isOn: $settings.prefs.driveAliveEnabled)
                Stepper("Write to drives every \(settings.prefs.driveAliveIntervalSeconds) seconds",
                        value: $settings.prefs.driveAliveIntervalSeconds, in: 10...600, step: 10)
                Text("Drive Alive periodically writes a tiny hidden file (.xamphetamine-drivealive) to each selected drive so it doesn't spin down.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if volumes.isEmpty { Text("No external drives are mounted.").foregroundStyle(.secondary) }
                ForEach(volumes, id: \.self) { url in
                    Toggle(isOn: Binding(
                        get: { settings.prefs.driveAliveVolumes.contains(url.path) },
                        set: { on in
                            if on { settings.prefs.driveAliveVolumes.append(url.path) }
                            else { settings.prefs.driveAliveVolumes.removeAll { $0 == url.path } }
                        })) {
                        Label(FileManager.default.displayName(atPath: url.path), systemImage: "externaldrive")
                    }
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
        .disabled(false)
    }
}

// MARK: - Stats

struct StatsTab: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        Form {
            Section("Since \(settings.prefs.stats.since.formatted(date: .long, time: .omitted))") {
                LabeledContent("Sessions started", value: "\(settings.prefs.stats.sessions)")
                LabeledContent("Total time awake", value: Fmt.duration(settings.prefs.stats.totalSeconds))
                LabeledContent("Longest session", value: Fmt.duration(settings.prefs.stats.longestSeconds))
                LabeledContent("Average session", value: settings.prefs.stats.sessions > 0
                               ? Fmt.duration(settings.prefs.stats.totalSeconds / Double(settings.prefs.stats.sessions)) : "—")
            }
            Section {
                Button("Reset Statistics", role: .destructive) { settings.prefs.stats = Stats() }
            }
        }
        .formStyle(.grouped)
    }
}
