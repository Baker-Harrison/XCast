import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCastKit

struct EnumPicker<E: Labeled>: View {
    let title: String
    @Binding var value: E
    var style: PickerStyleKind = .menu
    enum PickerStyleKind { case menu, segmented, radio }

    var body: some View {
        let picker = Picker(title, selection: $value) {
            ForEach(Array(E.allCases), id: \.self) { Text($0.label).tag($0) }
        }
        switch style {
        case .menu: picker.pickerStyle(.menu)
        case .segmented: picker.pickerStyle(.segmented)
        case .radio: picker.pickerStyle(.radioGroup)
        }
    }
}

struct SwitcherSettingsView: View {
    let module: SwitcherModule

    var body: some View {
        SettingsTabs([
            SettingsPane("Controls") { ControlsTab() },
            SettingsPane("Appearance") { AppearanceTab(context: module.context) },
            SettingsPane("Exceptions") { ExceptionsTab() },
            SettingsPane("General") { GeneralTab(context: module.context) },
        ])
        .environmentObject(module.prefs)
        .environmentObject(module.taps)
    }
}

struct SwitcherCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

struct ControlsTab: View {
    @EnvironmentObject var prefs: SwitcherPreferences
    @State private var selected = 0

    var body: some View {
        Form {
            Section {
                HStack {
                    let compact = prefs.value.shortcuts.count > 3
                    Picker("", selection: $selected) {
                        ForEach(prefs.value.shortcuts.indices, id: \.self) { i in
                            Text(compact ? "\(i + 1)" : "Shortcut \(i + 1)").tag(i)
                        }
                        Text("Gesture").tag(-1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Button { addShortcut() } label: { Image(systemName: "plus") }
                        .disabled(prefs.value.shortcuts.count >= SwitcherSettings.maxShortcuts)
                        .help("Up to 9 shortcuts")
                    Button { removeShortcut() } label: { Image(systemName: "minus") }
                        .disabled(prefs.value.shortcuts.count <= 1 || selected < 0)
                }
                SwitcherCaption("Give different groups of windows their own shortcuts.")
            } header: {
                Text("Shortcuts")
            }
            if selected == -1 {
                GestureSection()
            } else if prefs.value.shortcuts.indices.contains(selected) {
                ShortcutSection(index: selected)
            }
            AdditionalControls()
        }
        .formStyle(.grouped)
        .onChange(of: prefs.value.shortcuts.count) { _, n in if selected >= n { selected = n - 1 } }
    }

    private func addShortcut() {
        var sc = ShortcutConfig()
        sc.holdModifiers = prefs.value.shortcuts.first?.holdModifiers ?? sc.holdModifiers
        sc.nextKey = .unset
        prefs.value.shortcuts.append(sc)
        selected = prefs.value.shortcuts.count - 1
    }

    private func removeShortcut() {
        guard prefs.value.shortcuts.indices.contains(selected), prefs.value.shortcuts.count > 1 else { return }
        prefs.value.shortcuts.remove(at: selected)
        selected = max(0, selected - 1)
    }
}

struct ShortcutSection: View {
    @EnvironmentObject var prefs: SwitcherPreferences
    let index: Int

    private var currentShortcut: ShortcutConfig {
        prefs.value.shortcuts.indices.contains(index) ? prefs.value.shortcuts[index] : ShortcutConfig()
    }

    private var sc: Binding<ShortcutConfig> {
        Binding(
            get: { currentShortcut },
            set: { updated in
                guard prefs.value.shortcuts.indices.contains(index) else { return }
                prefs.value.shortcuts[index] = updated
            }
        )
    }

    var body: some View {
        Section {
            Toggle("Enabled", isOn: sc.enabled)
            LabeledContent("Hold") { ModifierRecorder(modifiers: sc.holdModifiers).frame(width: 110, height: 24) }
            LabeledContent("And press") { KeyRecorder(combo: sc.nextKey).frame(width: 110, height: 24) }
            if let conflict = conflictMessage { Text(conflict).font(.caption).foregroundStyle(.red) }
            if usesCommandTab {
                SwitcherCaption("This shortcut replaces the macOS app switcher (⌘⇥) while Window Switcher is on. It comes back when you turn the module off or quit XCast.")
            }
        } header: {
            Text("Shortcut \(index + 1)")
        }
        Section("Windows to Show") {
            EnumPicker(title: "Show windows from applications", value: sc.appsToShow)
            EnumPicker(title: "Show windows from Spaces", value: sc.spacesToShow)
            EnumPicker(title: "Show windows from screens", value: sc.screensToShow)
            EnumPicker(title: "Show minimized windows", value: sc.minimizedWindows)
            EnumPicker(title: "Show hidden windows", value: sc.hiddenWindows)
            EnumPicker(title: "Show fullscreen windows", value: sc.fullscreenWindows)
            EnumPicker(title: "Show apps with no open window", value: sc.windowlessApps)
        }
        Section("Ordering & Grouping") {
            EnumPicker(title: "Order windows by", value: sc.orderBy)
            EnumPicker(title: "Group tabs", value: sc.tabs)
            EnumPicker(title: "Group apps", value: sc.grouping)
            EnumPicker(title: "After keys are released", value: sc.releaseAction)
        }
    }

    private var usesCommandTab: Bool {
        let s = currentShortcut
        return s.holdFlags == .command && (s.nextKey.keyCode == KeyCode.tab || s.nextKey.keyCode == KeyCode.grave)
    }

    private var conflictMessage: String? {
        let me = currentShortcut
        guard me.nextKey.isSet else { return "Set a key to enable this shortcut." }
        for (i, other) in prefs.value.shortcuts.enumerated() where i != index && other.enabled {
            if other.holdFlags == me.holdFlags && other.nextKey == me.nextKey { return "Shortcut already assigned to: Shortcut \(i + 1)" }
        }
        if me.holdFlags == [.command, .option] && me.nextKey.keyCode == KeyCode.escape {
            return "macOS reserves ⌘⌥⎋ for Force Quit, so it can’t be used here."
        }
        return nil
    }
}

struct GestureSection: View {
    @EnvironmentObject var prefs: SwitcherPreferences

    var body: some View {
        Section("Trackpad Gesture") {
            EnumPicker(title: "Trigger", value: $prefs.value.gesture)
            Toggle("Trackpad haptic feedback", isOn: $prefs.value.hapticFeedback)
            SwitcherCaption("The gesture uses Shortcut 1’s window filters. You may need to turn off conflicting system gestures.")
            Button("Open Trackpad Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

struct AdditionalControls: View {
    @EnvironmentObject var prefs: SwitcherPreferences

    var body: some View {
        Section {
            LabeledContent("Select previous window") { ModifierRecorder(modifiers: $prefs.value.previousModifiers).frame(width: 110, height: 24) }
            recorder("Focus selected window", $prefs.value.focusKey)
            recorder("Cancel", $prefs.value.cancelKey)
            recorder("Search", $prefs.value.searchKey)
            recorder("Close window", $prefs.value.closeKey)
            recorder("Minimize/Deminimize window", $prefs.value.minimizeKey)
            recorder("Fullscreen/Defullscreen window", $prefs.value.fullscreenKey)
            recorder("Hide/Show app", $prefs.value.hideKey)
            recorder("Quit app", $prefs.value.quitKey)
        } header: {
            Text("While the Switcher Is Open")
        } footer: {
            SwitcherCaption("Keys are pressed while holding the shortcut’s modifiers. Click a field, then press ⌫ to clear it.")
        }
        Section("Additional Controls") {
            Toggle("Select windows using arrow keys", isOn: $prefs.value.arrowKeysEnabled)
            Toggle("Select windows using vim keys (h j k l)", isOn: $prefs.value.vimKeysEnabled)
            if prefs.value.vimKeysEnabled && [KeyCode.h, KeyCode.j, KeyCode.k, KeyCode.l].contains(prefs.value.hideKey.keyCode) && prefs.value.hideKey.flags.isEmpty {
                Text("Vim keys already assigned to other actions: Hide/Show app (vim keys take priority)").font(.caption).foregroundStyle(.orange)
            }
            Toggle("Select windows on mouse hover", isOn: $prefs.value.mouseHoverEnabled)
            EnumPicker(title: "Cursor follows focus", value: $prefs.value.cursorFollowsFocus)
        }
    }

    private func recorder(_ title: String, _ combo: Binding<KeyCombo>) -> some View {
        LabeledContent(title) { KeyRecorder(combo: combo).frame(width: 110, height: 24) }
    }
}
