import SwiftUI
import XCastKit

struct TriggersTab: View {
    let awake: AwakeModule
    @EnvironmentObject var settings: SettingsStore<AwakePreferences>
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Enable Triggers", isOn: $settings.value.triggersEnabled)
                    .toggleStyle(.switch)
                Text("Triggers start a session automatically while all of their conditions are met.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach($settings.value.triggers) { $t in
                            HStack(spacing: 8) {
                                Toggle("Enable trigger", isOn: $t.enabled).labelsHidden()
                                Text(t.name.isEmpty ? "Untitled" : t.name)
                                    .lineLimit(1)
                            }
                            .tag(t.id)
                        }
                        .onMove { settings.value.triggers.move(fromOffsets: $0, toOffset: $1) }
                    }
                    .listStyle(.inset)
                    Divider()
                    HStack(spacing: 2) {
                        Button(action: addTrigger) { Image(systemName: "plus").frame(width: 24, height: 22) }
                            .help("Add Trigger")
                        Button(action: removeSelected) { Image(systemName: "minus").frame(width: 24, height: 22) }
                            .disabled(selection == nil)
                            .help("Remove Trigger")
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
                .frame(width: 205)

                Divider()

                Group {
                    if let selectedID = selection, let binding = triggerBinding(for: selectedID) {
                        TriggerDetail(awake: awake, trigger: binding)
                            .id(selectedID)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.automatic").font(.system(size: 28)).foregroundStyle(.tertiary)
                            Text(settings.value.triggers.isEmpty ? "No Triggers" : "Select a Trigger")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(settings.value.triggers.isEmpty ? "Create a trigger to keep your Mac awake automatically." : "Choose a trigger from the list to edit its conditions.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                            if settings.value.triggers.isEmpty {
                                Button("New Trigger", action: addTrigger)
                                    .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selection == nil { selection = settings.value.triggers.first?.id }
        }
        .onChange(of: settings.value.triggers.map(\.id)) { _, ids in
            if let current = selection, !ids.contains(current) {
                selection = ids.first
            }
        }
    }

    private func triggerBinding(for id: UUID) -> Binding<Trigger>? {
        guard let initial = settings.value.triggers.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { settings.value.triggers.first(where: { $0.id == id }) ?? initial },
            set: { updated in
                guard let index = settings.value.triggers.firstIndex(where: { $0.id == id }) else { return }
                settings.value.triggers[index] = updated
            }
        )
    }

    private func addTrigger() {
        let t = Trigger(name: "Trigger \(settings.value.triggers.count + 1)")
        settings.value.triggers.append(t)
        selection = t.id
    }

    private func removeSelected() {
        guard let id = selection, let index = settings.value.triggers.firstIndex(where: { $0.id == id }) else { return }
        if settings.value.triggers.count > 1 {
            let nextIndex = index + 1 < settings.value.triggers.count ? index + 1 : index - 1
            selection = settings.value.triggers[nextIndex].id
        } else {
            selection = nil
        }
        settings.value.triggers.removeAll { $0.id == id }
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
                ForEach(trigger.conditions) { condition in
                    if let binding = conditionBinding(for: condition.id) {
                        ConditionRow(awake: awake, condition: binding) {
                            let id = condition.id
                            trigger.conditions.removeAll { $0.id == id }
                        }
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

    private func conditionBinding(for id: UUID) -> Binding<TriggerCondition>? {
        guard let initial = trigger.conditions.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { trigger.conditions.first(where: { $0.id == id }) ?? initial },
            set: { updated in
                guard let index = trigger.conditions.firstIndex(where: { $0.id == id }) else { return }
                trigger.conditions[index] = updated
            }
        )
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
