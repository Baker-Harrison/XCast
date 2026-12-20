import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCastKit

struct FocusSettingsView: View {
    @ObservedObject var model: FocusModel
    var body: some View {
        SettingsTabs([SettingsPane("Timer") { TimerTab() }, SettingsPane("Display") { DisplayTab() }, SettingsPane("Blocking") { BlockingTab() }]).environmentObject(model)
    }
}

private struct TimerTab: View {
    @EnvironmentObject var model: FocusModel
    var body: some View {
        Form {
            Section("Durations") {
                stepper("Focus session", $model.tomatoMinutes, 1...180, "min")
                stepper("Short break", $model.shortBreakMinutes, 0...120, "min")
                stepper("Long break", $model.longBreakMinutes, 1...120, "min")
                stepper("Long break every", $model.tomatoesUntilLong, 0...12, model.tomatoesUntilLong == 1 ? "session" : "sessions")
            }
            Section("When a Session Ends") {
                Picker("When a session ends", selection: $model.endMode) { ForEach(EndMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.radioGroup).labelsHidden()
                Toggle("Play sound", isOn: $model.playSound)
            }
        }.formStyle(.grouped)
    }
    private func stepper(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, _ unit: String) -> some View {
        Stepper(value: value, in: range) { HStack { Text(title); Spacer(); Text("\(value.wrappedValue) \(unit)").foregroundStyle(.secondary).monospacedDigit() } }
    }
}

private struct DisplayTab: View {
    @EnvironmentObject var model: FocusModel
    var body: some View {
        Form {
            Section("Menu Bar") {
                Toggle("Show the timer in the menu bar during a session", isOn: $model.showStatusItem)
                Toggle("Show the time next to the icon", isOn: $model.showMenuClock).disabled(!model.showStatusItem)
                Toggle("Hide seconds", isOn: $model.hideSeconds).disabled(!model.showStatusItem || !model.showMenuClock)
            }
            Section("Break Floater") {
                Picker("Appearance", selection: $model.appearance) { ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                Toggle("Keep the break timer on screen", isOn: $model.alwaysShowBreakTimer)
            }
            Section("Shortcut") {
                Picker("Show Focus Timer", selection: $model.hotkey) { ForEach(HotkeyPreset.allCases) { Text($0.label).tag($0) } }
                Text("A global shortcut that opens the Focus Timer workspace.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

private struct BlockingTab: View {
    @EnvironmentObject var model: FocusModel
    @State private var newSite = ""
    @State private var siteError: String?
    var body: some View {
        Form {
            Section {
                Toggle("Block websites and apps during focus sessions", isOn: $model.blockingEnabled)
                Text("Blocked sites are added to /etc/hosts while a focus session runs (requires admin password) and removed when it ends.").font(.caption).foregroundStyle(.secondary)
                if let problem = model.blockingProblem { Button("Retry") { model.refreshBlocking() }; Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout) }
            }
            Section("Websites") {
                if model.blockedSites.isEmpty { Text("No websites yet.").foregroundStyle(.secondary) }
                ForEach(model.blockedSites, id: \.self) { site in HStack { Text(site); Spacer(); removeButton { model.blockedSites.removeAll { $0 == site } } } }
                HStack { TextField("Add a website", text: $newSite, prompt: Text("example.com")).onSubmit(commitSite); Button("Add", action: commitSite).disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty) }
                if let siteError { Text(siteError).font(.caption).foregroundStyle(.red) }
            }
            Section("Apps") {
                if model.blockedApps.isEmpty { Text("No apps yet.").foregroundStyle(.secondary) }
                ForEach(model.blockedApps) { app in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)).resizable().frame(width: 18, height: 18)
                        Text(app.name); Spacer(); removeButton { model.blockedApps.removeAll { $0.bundleID == app.bundleID } }
                    }
                }
                HStack { Button("Add App…", action: addApp); Spacer(); Text("Hidden when you switch to them during a focus session.").font(.caption).foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped)
    }
    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.borderless).help("Remove")
    }
    private func commitSite() {
        guard let host = HostsFile.normalize(newSite) else { siteError = "Use a domain like twitter.com."; return }
        siteError = nil; if !model.blockedSites.contains(host) { model.blockedSites = (model.blockedSites + [host]).sorted() }; newSite = ""
    }
    private func addApp() {
        guard let url = FileDialogs.chooseFile(types: [.applicationBundle], initial: URL(fileURLWithPath: "/Applications")),
              let b = Bundle(url: url), let id = b.bundleIdentifier else { return }
        let name = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? (b.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? url.deletingPathExtension().lastPathComponent
        if !model.blockedApps.contains(where: { $0.bundleID == id }) {
            model.blockedApps = (model.blockedApps + [BlockedApp(bundleID: id, name: name)]).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}
