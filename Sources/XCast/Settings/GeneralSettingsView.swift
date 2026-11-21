import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

struct GeneralSettingsView: View {
    let environment: AppEnvironment
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardMonitor
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("XCast Hotkey") {
                    HotKeyRecorderField(
                        combo: Binding(get: { settings.launcherHotKey }, set: { settings.launcherHotKey = $0 ?? .defaultLauncher }),
                        defaultCombo: .defaultLauncher)
                }
                Toggle("Launch XCast at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundColor(.red)
                }
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
            }

            Section("Clipboard History") {
                Toggle("Record clipboard history", isOn: $settings.clipboardHistoryEnabled)
                Toggle("Capture copied images", isOn: $settings.clipboardCapturesImages)
                TextField("Ignored apps", text: $settings.clipboardIgnoredApps, prompt: Text("Comma-separated, e.g. Keychain Access, Terminal"))
                Picker("Keep up to", selection: $settings.clipboardHistoryLimit) {
                    ForEach([50, 100, 300, 500, 1000], id: \.self) { Text("\($0) entries").tag($0) }
                }
                HStack {
                    Text("\(clipboard.history.entries.count) entries stored")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Unpinned History") { clipboard.clear() }
                }
                Text("Content marked as concealed by password managers is never recorded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Search") {
                Toggle("Personalized ranking", isOn: $settings.personalizedRankingEnabled)
                HStack {
                    Text("Learns from what you type, when you launch and what you were using. Stored only on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Learned Data") { environment.usage.clearLearnedData() }
                }
            }

            Section("File Search") {
                Toggle("Only search my home folder", isOn: $settings.fileSearchInHomeOnly)
            }

            Section {
                Button("Review Permissions…") { environment.host.openPermissions() }
            } footer: {
                Text("Accessibility and the permissions modules use are on the Permissions page.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

