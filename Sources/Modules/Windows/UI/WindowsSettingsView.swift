import SwiftUI
import AppKit
import XCastKit

struct WindowsSettingsView: View {
    let store: Store
    let sync: CloudSync
    let hotKeys: HotKeyCenter

    var body: some View {
        SettingsTabs([
            SettingsPane("General") { PreferencesPane() },
            SettingsPane("Commands") { CommandsView() },
        ])
        .environmentObject(store)
        .environmentObject(sync)
        .environmentObject(hotKeys)
    }
}

private struct ValueStepper: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var scale: Double = 1
    var decimals = 0

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.\(decimals)f %@", value * scale, unit))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

struct PreferencesPane: View {
    @EnvironmentObject var s: Store
    @EnvironmentObject var sync: CloudSync
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Snap windows by dragging", isOn: $s.snapWindows)
                Toggle(isOn: $s.restoreToOriginalSize) {
                    Text("Restore windows to original size")
                    Text("Dragging a snapped window away gives it back the size it had before.")
                }
            } header: {
                Text("Mouse")
            } footer: {
                Text("Window Snapping is also in XCast’s menu bar menu, and every command is in the launcher. Set a command’s shortcut on the Commands tab.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Activation Areas") {
                Toggle("Highlight activation areas when dragging", isOn: $s.highlightActivationAreas)
                if s.highlightActivationAreas {
                    picker("Appearance", $s.activationAreaAppearance, AreaAppearance.allCases)
                    ValueStepper(title: "Outline", value: $s.activationAreaOutline, range: 0...6, step: 1, unit: "pt")
                }
                ValueStepper(title: "Scale of regular areas", value: $s.activationAreaScale, range: 0.3...1, step: 0.05, unit: "%", scale: 100)
                ValueStepper(title: "Width of screen edge areas", value: $s.activationAreaEdgeWidth, range: 1...40, step: 1, unit: "pt")
            }

            Section("Target Areas") {
                picker("Appearance", $s.targetAreaAppearance, TargetAppearance.allCases)
                ValueStepper(title: "Outline", value: $s.targetAreaOutline, range: 0...6, step: 1, unit: "pt")
            }

            Section("Green Button") {
                Toggle(isOn: $s.showGreenButtonMenu) {
                    Text("Show commands on the green button")
                    Text("Resting the pointer on a window’s green button shows a menu of commands.")
                }
                if s.showGreenButtonMenu {
                    ValueStepper(title: "Hover delay", value: $s.greenButtonDelay, range: 0...2, step: 0.1, unit: "s", decimals: 1)
                    picker("Appearance", $s.greenButtonAppearance, GreenButtonAppearance.allCases)
                    Picker(selection: $s.greenButtonModifier) {
                        ForEach(GreenButtonModifier.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    } label: {
                        Text("Key for the system menu")
                        Text("Hold it while pointing at the green button to get the macOS menu instead.")
                    }
                }
            }

            Section("Spacing") {
                Toggle("Add margins around windows", isOn: $s.paddingEnabled)
                if s.paddingEnabled {
                    ValueStepper(title: "Margin", value: $s.padding, range: 0...64, step: 1, unit: "pt")
                    Toggle(isOn: $s.fitTightlyToScreenEdges) {
                        Text("Fit tightly to screen edges")
                        Text("No margin where a window meets the edge of the screen.")
                    }
                }
            }

            Section("Ignored Apps") {
                if s.ignoredApps.isEmpty {
                    Text("None. Use “Ignore” in the Window Snapping menu, or the launcher, while an app is in front.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(s.ignoredApps, id: \.self) { id in
                        HStack {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            }
                            Text(Self.appName(id))
                            Spacer()
                            Button("Stop Ignoring") { s.toggleIgnored(id) }
                        }
                    }
                }
            }

            Section("iCloud") {
                if CloudSync.isAvailable {
                    Toggle(isOn: Binding(get: { sync.enabled }, set: { sync.requestEnable($0) })) {
                        Text("Sync commands and settings via iCloud")
                        Text("Keeps your commands and settings the same on all your Macs." + (sync.lastSyncText.map { " Last synced \($0)." } ?? ""))
                    }
                } else {
                    Toggle(isOn: .constant(false)) {
                        Text("Sync commands and settings via iCloud")
                        Text("Not available in this version of XCast. Your commands and settings stay on this Mac.")
                    }
                    .disabled(true)
                }
            }

            Section {
                LabeledContent("Restore defaults") {
                    Button("Restore…") { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Restore Window Snapping defaults?", isPresented: $confirmReset) {
            Button("Restore All") { s.resetPreferences(); s.resetCommands() }
            Button("Restore Commands") { s.resetCommands() }
            Button("Restore Preferences") { s.resetPreferences() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restoring commands replaces your shortcuts, activation areas and custom commands.")
        }
    }

    private func picker<T: Hashable & RawRepresentable>(_ title: String, _ b: Binding<T>, _ all: [T]) -> some View where T.RawValue == String {
        Picker(title, selection: b) { ForEach(all, id: \.self) { Text($0.rawValue).tag($0) } }
    }

    static func appName(_ bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }
}
