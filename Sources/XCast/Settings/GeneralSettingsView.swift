import AppKit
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

    private var unpinnedCount: Int {
        clipboard.history.entries.filter { !$0.isPinned }.count
    }

    private var pinnedCount: Int {
        clipboard.history.entries.count - unpinnedCount
    }

    private var clipboardSummary: String {
        let total = clipboard.history.entries.count
        if pinnedCount > 0 {
            return "\(total) \(total == 1 ? "entry" : "entries") (\(pinnedCount) pinned)"
        }
        return "\(total) \(total == 1 ? "entry" : "entries") stored"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("XCast Hotkey") {
                    HotKeyRecorderField(
                        combo: Binding(get: { settings.launcherHotKey }, set: { settings.launcherHotKey = $0 ?? .defaultLauncher }),
                        defaultCombo: .defaultLauncher,
                        recordingChanged: { environment.setHotKeyPaused($0) })
                }
                Toggle("Launch XCast at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
            }

            Section("Clipboard History") {
                Toggle("Record clipboard history", isOn: $settings.clipboardHistoryEnabled)
                Toggle("Capture copied images", isOn: $settings.clipboardCapturesImages)
                    .disabled(!settings.clipboardHistoryEnabled)
                TextField("Ignored apps", text: $settings.clipboardIgnoredApps,
                          prompt: Text("Comma-separated, e.g. Keychain Access, Terminal"))
                    .disabled(!settings.clipboardHistoryEnabled)
                Picker("Keep up to", selection: $settings.clipboardHistoryLimit) {
                    ForEach([50, 100, 300, 500, 1000], id: \.self) { Text("\($0) entries").tag($0) }
                }
                .disabled(!settings.clipboardHistoryEnabled)
                HStack {
                    Text(clipboardSummary)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Unpinned History") { clipboard.clear() }
                        .disabled(unpinnedCount == 0)
                }
                Text("Content marked as concealed by password managers is never recorded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Search") {
                Toggle("Personalized ranking", isOn: $settings.personalizedRankingEnabled)
                HStack(alignment: .center, spacing: 12) {
                    Text("Learns from what you type, when you launch and what you were using. Stored only on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Learned Data") {
                        environment.usage.clearLearnedData()
                        environment.host.showHUD("Cleared learned search data", symbol: "checkmark.circle.fill")
                    }
                }
            }

            Section("File Search") {
                Toggle("Only search my home folder", isOn: $settings.fileSearchInHomeOnly)
            }

            Section {
                Button("Review Permissions…") { environment.host.openPermissions() }
            } footer: {
                Text("Accessibility and the permissions modules use are on the Permissions page.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { syncLaunchAtLogin() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            syncLaunchAtLogin()
        }
    }

    private func syncLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginError = nil
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginError = error.localizedDescription
        }
    }
}
