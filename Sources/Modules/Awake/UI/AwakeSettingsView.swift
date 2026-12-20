import AppKit
import SwiftUI
import XCastKit

struct AwakeSettingsView: View {
    let awake: AwakeModule
    @ObservedObject private var settings: SettingsStore<AwakePreferences>
    @ObservedObject private var sessions: SessionManager
    @State private var volumes = SystemProbe.externalVolumes()
    @State private var selectedTrigger: UUID?

    init(awake: AwakeModule) { self.awake = awake; settings = awake.settings; sessions = awake.sessions }

    var body: some View {
        SettingsTabs([
            SettingsPane("General") { generalTab }, SettingsPane("Sessions") { sessionsTab },
            SettingsPane("Triggers") { triggersTab }, SettingsPane("Drive Alive") { driveAliveTab },
            SettingsPane("Stats") { statsTab },
        ])
    }

    private var generalTab: some View {
        Form {
            Section("Startup") { Toggle("Start session on launch", isOn: $settings.value.startSessionAtLaunch) }
            Section("Menu Bar") {
                Picker("Session icon", selection: $settings.value.iconStyle) { ForEach(IconStyle.allCases) { Label($0.label, systemImage: $0.activeSymbol).tag($0) } }
                Toggle("Show remaining time", isOn: $settings.value.showRemainingTime)
                Toggle("Toggle shortcut (\(AwakeModule.hotKeyCombo.displayString))", isOn: $settings.value.hotkeyEnabled)
            }
            Section("Notifications") {
                Toggle("Notify when a session starts", isOn: $settings.value.notifyOnStart)
                Toggle("Notify when a session ends", isOn: $settings.value.notifyOnEnd)
                Picker("Warn before a timed session ends", selection: $settings.value.notifyBeforeEndMinutes) {
                    Text("Off").tag(0); ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) min before").tag($0) }
                }
            }
            Section("Sleep") { Toggle("End session when the Mac is put to sleep manually", isOn: $settings.value.endSessionOnSleep) }
        }.formStyle(.grouped)
    }

    private var sessionsTab: some View {
        Form {
            Section("Default Session") {
                Picker("Default duration", selection: $settings.value.defaultDurationMinutes) {
                    Text("Indefinitely").tag(0); ForEach([5, 15, 30, 60, 120, 180, 240, 480], id: \.self) { Text(AwakeFormat.duration(Double($0) * 60)).tag($0) }
                }
                Text("Used by “Start Session”, the global shortcut and session-at-launch.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Default Session Options") { optionsEditor($settings.value.defaultOptions) }
            if let s = sessions.session {
                Section("Current Session") {
                    LabeledContent("Type", value: s.kind.title); LabeledContent("Started", value: AwakeFormat.dateTime(s.started))
                    if let e = s.endDate { LabeledContent("Ends", value: AwakeFormat.dateTime(e)) }
                    Button("End Session") { awake.endSessionByUser() }
                }
            }
        }.formStyle(.grouped)
    }

    @ViewBuilder private func optionsEditor(_ options: Binding<SessionOptions>) -> some View {
        Toggle("Allow display to sleep (keep only the system awake)", isOn: options.allowDisplaySleep)
        Toggle("Prevent sleep when the display is closed (uses pmset)", isOn: options.preventClosedDisplaySleep)
        HStack { Toggle("Move cursor when idle", isOn: options.moveCursor); Spacer(); Stepper("every \(options.wrappedValue.moveCursorMinutes) min", value: options.moveCursorMinutes, in: 1...60).disabled(!options.wrappedValue.moveCursor) }
        Toggle("End session when switching to battery power", isOn: options.endOnBatteryPower)
        HStack { Toggle("End session when battery falls to", isOn: options.batteryThresholdEnabled); Spacer(); Stepper("\(options.wrappedValue.batteryThreshold)%", value: options.batteryThreshold, in: 5...95, step: 5).disabled(!options.wrappedValue.batteryThresholdEnabled) }
    }

    private var driveAliveTab: some View {
        Form {
            Section {
                Toggle("Keep selected drives from sleeping during sessions", isOn: $settings.value.driveAliveEnabled)
                Stepper("Write every \(settings.value.driveAliveIntervalSeconds) seconds", value: $settings.value.driveAliveIntervalSeconds, in: 10...600, step: 10).disabled(!settings.value.driveAliveEnabled)
            }
            Section {
                if volumes.isEmpty { Text("No external drives are mounted.").foregroundStyle(.secondary) }
                ForEach(volumes, id: \.self) { url in
                    Toggle(isOn: Binding(get: { settings.value.driveAliveVolumes.contains(url.path) }, set: { on in
                        if on { if !settings.value.driveAliveVolumes.contains(url.path) { settings.value.driveAliveVolumes.append(url.path) } }
                        else { settings.value.driveAliveVolumes.removeAll { $0 == url.path } }
                    })) { Label(FileManager.default.displayName(atPath: url.path), systemImage: "externaldrive") }.disabled(!settings.value.driveAliveEnabled)
                }
            } header: { HStack { Text("Drives"); Spacer(); Button("Refresh") { volumes = SystemProbe.externalVolumes() }.controlSize(.small) } }
        }.formStyle(.grouped)
    }

    private var statsTab: some View {
        Form {
            Section("Since \(settings.value.stats.since.formatted(date: .long, time: .omitted))") {
                LabeledContent("Sessions started", value: "\(settings.value.stats.sessions)")
                LabeledContent("Total time awake", value: AwakeFormat.duration(settings.value.stats.totalSeconds))
                LabeledContent("Longest session", value: AwakeFormat.duration(settings.value.stats.longestSeconds))
                LabeledContent("Average session", value: settings.value.stats.averageSeconds.map(AwakeFormat.duration) ?? "—")
            }
            Section { Button("Reset Statistics", role: .destructive) { settings.value.stats = AwakeStats() } }
        }.formStyle(.grouped)
    }

    private var triggersTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle("Enable Triggers", isOn: $settings.value.triggersEnabled).toggleStyle(.switch).padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(selection: $selectedTrigger) {
                        ForEach($settings.value.triggers) { $t in
                            HStack(spacing: 8) { Toggle("Enable", isOn: $t.enabled).labelsHidden(); Text(t.name.isEmpty ? "Untitled" : t.name).lineLimit(1) }.tag(t.id)
                        }.onMove { settings.value.triggers.move(fromOffsets: $0, toOffset: $1) }
                    }.listStyle(.inset)
                    Divider()
                    HStack(spacing: 2) {
                        Button { let t = Trigger(name: "Trigger \(settings.value.triggers.count + 1)"); settings.value.triggers.append(t); selectedTrigger = t.id } label: { Image(systemName: "plus").frame(width: 24, height: 22) }
                        Button {
                            guard let id = selectedTrigger, let i = settings.value.triggers.firstIndex(where: { $0.id == id }) else { return }
                            selectedTrigger = settings.value.triggers.count > 1 ? settings.value.triggers[i + 1 < settings.value.triggers.count ? i + 1 : i - 1].id : nil
                            settings.value.triggers.removeAll { $0.id == id }
                        } label: { Image(systemName: "minus").frame(width: 24, height: 22) }.disabled(selectedTrigger == nil)
                        Spacer()
                    }.buttonStyle(.borderless).padding(.horizontal, 6).padding(.vertical, 4)
                }.frame(width: 205)
                Divider()
                if let id = selectedTrigger, let idx = settings.value.triggers.firstIndex(where: { $0.id == id }) {
                    triggerDetail($settings.value.triggers[idx]).id(id).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "bolt.badge.automatic").font(.system(size: 28)).foregroundStyle(.tertiary)
                        Text(settings.value.triggers.isEmpty ? "No Triggers" : "Select a Trigger").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { if selectedTrigger == nil { selectedTrigger = settings.value.triggers.first?.id } }
        .onChange(of: settings.value.triggers.map(\.id)) { _, ids in if let c = selectedTrigger, !ids.contains(c) { selectedTrigger = ids.first } }
    }

    private func triggerDetail(_ trigger: Binding<Trigger>) -> some View {
        Form {
            Section {
                TextField("Name", text: trigger.name); Toggle("Enabled", isOn: trigger.enabled)
                TimelineView(.periodic(from: .now, by: 3)) { _ in
                    let met = trigger.wrappedValue.matches(awake.system.readings())
                    Label(met ? "All conditions are currently met" : "Conditions are not currently met",
                          systemImage: met ? "checkmark.circle.fill" : "xmark.circle").foregroundStyle(met ? .green : .secondary)
                }
            }
            Section("Conditions — all must be met") {
                ForEach(trigger.conditions) { $c in let id = c.id; conditionRow($c) { trigger.wrappedValue.conditions.removeAll { $0.id == id } } }
                Menu { ForEach(ConditionType.allCases) { type in Button { trigger.wrappedValue.conditions.append(TriggerCondition(type: type)) } label: { Label(type.label, systemImage: type.symbol) } } } label: { Label("Add Condition", systemImage: "plus") }.fixedSize()
            }
            Section("Session Options") { optionsEditor(trigger.options) }
        }.formStyle(.grouped)
    }

    private func conditionRow(_ condition: Binding<TriggerCondition>, onDelete: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: condition.wrappedValue.type.symbol).frame(width: 20)
                Picker("", selection: condition.type) { ForEach(ConditionType.allCases) { Text($0.label).tag($0) } }.labelsHidden().fixedSize()
                Toggle("Invert", isOn: condition.negate); Spacer()
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.buttonStyle(.borderless)
            }
            Group {
                switch condition.wrappedValue.type {
                case .appRunning:
                    HStack { TextField("Bundle identifier", text: condition.text, prompt: Text("com.apple.Safari")); Menu("Choose") { ForEach(SystemProbe.userApps(), id: \.processIdentifier) { a in Button(a.localizedName ?? a.bundleIdentifier ?? "?") { condition.wrappedValue.text = a.bundleIdentifier ?? "" } } }.fixedSize() }
                case .batteryAbove: Stepper("Above \(condition.wrappedValue.number)%", value: condition.number, in: 0...100, step: 5)
                case .schedule:
                    HStack { DatePicker("From", selection: timeBinding(condition.startMinutes), displayedComponents: .hourAndMinute); DatePicker("to", selection: timeBinding(condition.endMinutes), displayedComponents: .hourAndMinute) }.fixedSize()
                    HStack(spacing: 4) {
                        let syms = Calendar.current.veryShortWeekdaySymbols
                        ForEach(1...7, id: \.self) { day in let on = condition.wrappedValue.weekdays.contains(day); Button(syms[day - 1]) { if on { condition.wrappedValue.weekdays.remove(day) } else { condition.wrappedValue.weekdays.insert(day) } }.buttonStyle(.bordered).tint(on ? .accentColor : .secondary).opacity(on ? 1 : 0.5) }
                    }
                case .wifi:
                    HStack { TextField("Network name (SSID)", text: condition.text); Button("Use Current") { condition.wrappedValue.text = SystemProbe.currentSSID() ?? condition.wrappedValue.text } }
                    if !awake.context.isGranted(.location) { HStack { Text("Location access required for Wi-Fi.").font(.caption).foregroundStyle(.secondary); Button("Grant Access") { awake.context.host.requestPermission(.location, for: awake.name) }.controlSize(.small) } }
                case .usbDevice: HStack { TextField("Device name contains", text: condition.text); Menu("Choose") { ForEach(SystemProbe.usbDeviceNames(), id: \.self) { n in Button(n) { condition.wrappedValue.text = n } } }.fixedSize() }
                case .powerAdapter, .externalDisplay, .audioPlaying: EmptyView()
                }
            }.padding(.leading, 28)
        }.padding(.vertical, 2)
    }

    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }
}
