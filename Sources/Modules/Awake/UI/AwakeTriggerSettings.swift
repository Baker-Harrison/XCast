import SwiftUI
import XCastKit

struct TriggersTab: View {
    let awake: AwakeModule
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Toggle("Enable Triggers", isOn: $settings.value.triggersEnabled)
                    .toggleStyle(.switch)
                Spacer()
                Text("Triggers start a session automatically while all of their conditions are met.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach($settings.value.triggers) { $t in
                            HStack {
                                Toggle("", isOn: $t.enabled).labelsHidden()
                                Text(t.name.isEmpty ? "Untitled" : t.name)
                            }
                            .tag(t.id)
                        }
                        .onMove { settings.value.triggers.move(fromOffsets: $0, toOffset: $1) }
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
                    if let idx = settings.value.triggers.firstIndex(where: { $0.id == selection }) {
                        TriggerDetail(awake: awake, trigger: $settings.value.triggers[idx])
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.automatic").font(.largeTitle).foregroundStyle(.secondary)
                            Text(settings.value.triggers.isEmpty ? "Click + to create a trigger." : "Select a trigger.")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func addTrigger() {
        let t = Trigger(name: "Trigger \(settings.value.triggers.count + 1)")
        settings.value.triggers.append(t)
        selection = t.id
    }

    private func removeSelected() {
        guard let id = selection else { return }
        selection = nil
        MainThread.next { settings.value.triggers.removeAll { $0.id == id } }
    }
}

struct TriggerDetail: View {
    let awake: AwakeModule
    @Binding var trigger: Trigger

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $trigger.name)
                Toggle("Enabled", isOn: $trigger.enabled)
                TimelineView(.periodic(from: .now, by: 3)) { _ in
                    let met = trigger.matches(awake.system.readings())
                    Label(met ? "All conditions are currently met" : "Conditions are not currently met",
                          systemImage: met ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(met ? .green : .secondary)
                }
            }
            Section("Conditions — all must be met") {
                ForEach($trigger.conditions) { $c in
                    ConditionRow(awake: awake, condition: $c) {
                        let id = c.id
                        MainThread.next { trigger.conditions.removeAll { $0.id == id } }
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
    }
}

struct ConditionRow: View {
    let awake: AwakeModule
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
            if !awake.context.isGranted(.location) {
                HStack {
                    Text("macOS requires Location access to read Wi-Fi names.").font(.caption).foregroundStyle(.secondary)
                    Button("Grant Access") { awake.context.host.requestPermission(.location, for: awake.name) }.controlSize(.small)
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
