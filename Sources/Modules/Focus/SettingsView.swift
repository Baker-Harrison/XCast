import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCastKit

/// Focus Timer's page in XCast Settings.
struct FocusSettingsView: View {
    @ObservedObject var model: FocusModel

    var body: some View {
        SettingsTabs([
            SettingsPane("Timer") { TimerTab() },
            SettingsPane("Display") { DisplayTab() },
            SettingsPane("Blocking") { BlockingTab() },
        ])
        .environmentObject(model)
    }
}

// MARK: - Timer

private struct TimerTab: View {
    @EnvironmentObject var model: FocusModel

    var body: some View {
        Form {
            Section("Durations") {
                stepper("Focus session", value: $model.tomatoMinutes, range: 1...180, unit: "min")
                stepper("Short break", value: $model.shortBreakMinutes, range: 0...120, unit: "min")
                stepper("Long break", value: $model.longBreakMinutes, range: 1...120, unit: "min")
                stepper("Long break every", value: $model.tomatoesUntilLong, range: 0...12,
                        unit: model.tomatoesUntilLong == 1 ? "session" : "sessions")
                Text("Set “Long break every” to 0 to never take long breaks. Type “focus 50” or “break 10” in the launcher for a one-off length.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("When a Session Ends") {
                Picker("When a session ends", selection: $model.endMode) {
                    ForEach(EndMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text(model.endMode.detail)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Play a sound when a session ends", isOn: $model.playSound)
            }
        }
        .formStyle(.grouped)
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue) \(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

// MARK: - Display

private struct DisplayTab: View {
    @EnvironmentObject var model: FocusModel

    var body: some View {
        Form {
            Section("Menu Bar") {
                Toggle("Show the timer in the menu bar during a session", isOn: $model.showStatusItem)
                Toggle("Show the time next to the icon", isOn: $model.showMenuClock)
                    .disabled(!model.showStatusItem)
                Toggle("Hide seconds", isOn: $model.hideSeconds)
                    .disabled(!model.showStatusItem || !model.showMenuClock)
                Text("It appears in XCast’s menu bar item. Focus Timer is always in XCast’s menu and in the launcher.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Windows") {
                Picker("Appearance", selection: $model.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Keep the timer window on top", isOn: $model.pinOnTop)
                Toggle("Keep the break timer on screen", isOn: $model.alwaysShowBreakTimer)
            }
            Section("Shortcut") {
                Picker("Show Focus Timer", selection: $model.hotkey) {
                    ForEach(HotkeyPreset.allCases) { Text($0.label).tag($0) }
                }
                Text("A global shortcut that brings the timer window forward. Hold Option and click Stop in the timer window to pause.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Blocking

private struct BlockingTab: View {
    @EnvironmentObject var model: FocusModel
    @State private var newSite = ""
    @State private var siteError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Block websites and apps during focus sessions", isOn: $model.blockingEnabled)
                Text("While a focus session runs, the sites below are pointed at your own Mac in /etc/hosts so they don’t load. macOS asks for your administrator password when a session starts and when it ends. Turn blocking off any time and the sites are removed.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let problem = model.blockingProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            Section("Websites") {
                if model.blockedSites.isEmpty {
                    Text("No websites yet.").foregroundStyle(.secondary)
                }
                ForEach(model.blockedSites, id: \.self) { site in
                    HStack {
                        Text(site)
                        Spacer()
                        removeButton { model.blockedSites.removeAll { $0 == site } }
                    }
                }
                HStack {
                    TextField("Add a website", text: $newSite, prompt: Text("example.com"))
                        .onSubmit(commitSite)
                    Button("Add", action: commitSite)
                        .disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let siteError {
                    Text(siteError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Apps") {
                if model.blockedApps.isEmpty {
                    Text("No apps yet.").foregroundStyle(.secondary)
                }
                ForEach(model.blockedApps) { app in
                    HStack {
                        Image(nsImage: icon(for: app))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(app.name)
                        Spacer()
                        removeButton { model.blockedApps.removeAll { $0.bundleID == app.bundleID } }
                    }
                }
                HStack {
                    Button("Add App…", action: addApp)
                    Spacer()
                    Text("Hidden when you switch to them during a focus session. They aren’t quit.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("Remove")
    }

    private func icon(for app: BlockedApp) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    private func commitSite() {
        guard let host = HostsFile.normalize(newSite) else {
            siteError = "Use a domain like twitter.com."
            return
        }
        siteError = nil
        if !model.blockedSites.contains(host) {
            model.blockedSites.append(host)
            model.blockedSites.sort()
        }
        newSite = ""
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        var apps = model.blockedApps
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
            let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            if !apps.contains(where: { $0.bundleID == id }) {
                apps.append(BlockedApp(bundleID: id, name: name))
            }
        }
        apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        model.blockedApps = apps
    }
}
