import SwiftUI
import XCastKit

struct AgentsSettingsView: View {
    @ObservedObject var store: AgentStore
    @ObservedObject var preferences: AgentPreferences

    var body: some View {
        SettingsTabs([
            SettingsPane("General") { GeneralAgentsTab(store: store, preferences: preferences) },
            SettingsPane("New Threads") { DefaultsAgentsTab(store: store, preferences: preferences) },
            SettingsPane("Folders") { FoldersAgentsTab(store: store, preferences: preferences) },
        ])
    }
}

struct GeneralAgentsTab: View {
    @ObservedObject var store: AgentStore
    @ObservedObject var preferences: AgentPreferences

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") { Text(statusText).foregroundStyle(statusColor) }
                TextField("Custom claude path", text: $preferences.claudePath, prompt: Text(store.claudeExecutable ?? "~/.local/bin/claude"))
                Button("Check Again") { store.refreshAvailability() }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("XCast runs the Claude Code you installed, signed in with your own Claude account. It never reads or stores your sign-in.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Launcher") {
                Toggle("Show threads that need you at the top of the launcher", isOn: $preferences.showsInLauncherRoot)
                Toggle("Notify when a thread finishes or needs you", isOn: $preferences.notifies)
            }
            Section {
                Toggle("Name threads automatically", isOn: $preferences.autoTitles)
                Picker("Model for titles", selection: $preferences.titleModel) {
                    ForEach(store.catalog.models) { model in Text(model.menuTitle).tag(model.value) }
                    if !store.catalog.models.contains(where: { $0.value == preferences.titleModel }) {
                        Text(preferences.titleModel).tag(preferences.titleModel)
                    }
                }
                .disabled(!preferences.autoTitles)
            } header: {
                Text("Titles")
            } footer: {
                Text("When on, XCast asks the chosen model for a short title after a thread's first reply. This uses a little of your plan. When off, the first line of your message is the title.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Running Threads") {
                Stepper("Run at most \(preferences.maxConcurrentThreads) threads at once", value: $preferences.maxConcurrentThreads, in: 1...12)
                Picker("Close idle Claude Code processes after", selection: $preferences.idleShutdownMinutes) {
                    Text("Never").tag(0)
                    ForEach([5, 10, 30, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var statusText: String {
        switch store.availability {
        case .checking: "Checking…"
        case .ready: "Ready"
        case .notInstalled: "Not installed"
        case .loggedOut: "Signed out — run `claude` in Terminal to sign in"
        }
    }

    private var statusColor: Color {
        store.availability == .ready ? .green : (store.availability == .checking ? .secondary : .orange)
    }
}

struct DefaultsAgentsTab: View {
    @ObservedObject var store: AgentStore
    @ObservedObject var preferences: AgentPreferences

    var body: some View {
        Form {
            Section {
                Picker("Model", selection: $preferences.defaultOptions.model) {
                    ForEach(store.catalog.models) { model in Text(model.menuTitle).tag(model.value) }
                }
                Picker("Reasoning", selection: $preferences.defaultOptions.effort) {
                    ForEach(ReasoningEffort.allCases) { Text($0.title).tag($0) }
                }
                Picker("Permissions", selection: $preferences.defaultOptions.permissionMode) {
                    ForEach(AgentPermissionMode.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Ultracode", isOn: $preferences.defaultOptions.ultracode)
                Picker("Speed", selection: $preferences.defaultOptions.speed) {
                    Text("Standard").tag(AgentSpeed.standard)
                    Text("Fast").tag(AgentSpeed.fast)
                }
            } header: {
                Text("Defaults")
            } footer: {
                Text("New threads start with these. Each folder remembers the last choices you made in it, and you can change them per thread from the model button in the message box.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct FoldersAgentsTab: View {
    @ObservedObject var store: AgentStore
    @ObservedObject var preferences: AgentPreferences
    @State private var newRoot = ""

    var body: some View {
        Form {
            Section {
                ForEach(preferences.scanRoots, id: \.self) { root in
                    HStack {
                        Text(root)
                        Spacer()
                        Button { preferences.scanRoots.removeAll { $0 == root } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Add a folder, like ~/Work", text: $newRoot).onSubmit(add)
                    Button("Add", action: add).disabled(newRoot.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Button("Rescan Now") { store.refreshRepositories() }
                LabeledContent("Repositories found") { Text("\(store.repositories.count)") }
            } header: {
                Text("Where to look for projects")
            } footer: {
                Text("The folder picker suggests git repositories inside these folders, after your recent folders.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let root = newRoot.trimmingCharacters(in: .whitespaces)
        guard !root.isEmpty, !preferences.scanRoots.contains(root) else { return }
        preferences.scanRoots.append(root)
        newRoot = ""
        store.refreshRepositories()
    }
}
