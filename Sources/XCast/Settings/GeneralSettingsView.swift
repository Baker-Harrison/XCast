import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardMonitor
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("XCast Hotkey") {
                    HotKeyRecorder(combo: $settings.launcherHotKey)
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

            Section("File Search") {
                Toggle("Only search my home folder", isOn: $settings.fileSearchInHomeOnly)
            }

            Section {
                Button("Review Permissions…") { XCastHost.openPermissions() }
            } footer: {
                Text("Accessibility and the permissions modules use are on the Permissions page.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct HotKeyRecorder: View {
    @Binding var combo: HotKeyCombo
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                isRecording ? stop() : start()
            } label: {
                Text(isRecording ? "Press shortcut…" : combo.displayString)
                    .frame(minWidth: 120)
            }
            if combo != .defaultLauncher {
                Button {
                    combo = .defaultLauncher
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .help("Reset to ⌥Space")
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            if let newCombo = HotKeyCombo(event: event) {
                combo = newCombo
                stop()
                return nil
            }
            return event
        }
    }

    private func stop() {
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
