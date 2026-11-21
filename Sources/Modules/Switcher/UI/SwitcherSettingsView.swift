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

private struct Caption: View {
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
                    Picker("", selection: $selected) {
                        ForEach(prefs.value.shortcuts.indices, id: \.self) { i in Text("Shortcut \(i + 1)").tag(i) }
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
                Caption("Give different groups of windows their own shortcuts.")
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

    private var sc: Binding<ShortcutConfig> { $prefs.value.shortcuts[index] }

    var body: some View {
        Section {
            Toggle("Enabled", isOn: sc.enabled)
            LabeledContent("Hold") { ModifierRecorder(modifiers: sc.holdModifiers).frame(width: 110, height: 24) }
            LabeledContent("And press") { KeyRecorder(combo: sc.nextKey).frame(width: 110, height: 24) }
            if let conflict = conflictMessage { Text(conflict).font(.caption).foregroundStyle(.red) }
            if usesCommandTab {
                Caption("This shortcut replaces the macOS app switcher (⌘⇥) while Window Switcher is on. It comes back when you turn the module off or quit XCast.")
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
        let s = prefs.value.shortcuts[index]
        return s.holdFlags == .command && (s.nextKey.keyCode == KeyCode.tab || s.nextKey.keyCode == KeyCode.grave)
    }

    private var conflictMessage: String? {
        let me = prefs.value.shortcuts[index]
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
            Caption("The gesture uses Shortcut 1’s window filters. You may need to turn off conflicting system gestures.")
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
            Caption("Keys are pressed while holding the shortcut’s modifiers. Click a field, then press ⌫ to clear it.")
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

struct AppearanceTab: View {
    let context: ModuleContext
    @EnvironmentObject var prefs: SwitcherPreferences
    @State private var srGranted = false

    var body: some View {
        Form {
            Section("Style") {
                HStack(spacing: 16) {
                    ForEach(Array(SwitcherStyle.allCases), id: \.self) { style in
                        Button { prefs.value.style = style } label: {
                            VStack {
                                Image(systemName: style.symbol).font(.system(size: 30)).frame(width: 96, height: 52)
                                Text(style.label)
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(prefs.value.style == style ? Color.accentColor.opacity(0.2) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(prefs.value.style == style ? Color.accentColor : Color.secondary.opacity(0.3)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                if !srGranted && prefs.value.style == .thumbnails {
                    HStack {
                        Text("Without Screen Recording access, the switcher shows app icons instead of thumbnails.")
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Open Permissions…") { context.host.openPermissions() }
                    }
                }
            }
            Section("Appearance") {
                EnumPicker(title: "Size", value: $prefs.value.size, style: .segmented)
                EnumPicker(title: "Theme", value: $prefs.value.theme, style: .segmented)
                EnumPicker(title: "Show titles", value: $prefs.value.titleContent)
                EnumPicker(title: "Title truncation", value: $prefs.value.titleTruncation, style: .segmented)
                EnumPicker(title: "Show on", value: $prefs.value.showOnScreen)
                LabeledContent("Max width on screen") {
                    HStack { Slider(value: $prefs.value.maxWidthPercent, in: 20...100, step: 5); Text("\(Int(prefs.value.maxWidthPercent))%").monospacedDigit().frame(width: 44, alignment: .trailing) }
                }
                LabeledContent("Max height on screen") {
                    HStack { Slider(value: $prefs.value.maxHeightPercent, in: 20...100, step: 5); Text("\(Int(prefs.value.maxHeightPercent))%").monospacedDigit().frame(width: 44, alignment: .trailing) }
                }
                if prefs.value.style == .appIcons {
                    Toggle("Show titles under app icons (otherwise only for the selected one)", isOn: $prefs.value.appIconsShowTitles)
                }
                Toggle("Hide status icons", isOn: $prefs.value.hideStatusIcons)
                    .help("Status icons show whether a window is minimized, hidden or fullscreen.")
                Toggle("Hide Space number labels", isOn: $prefs.value.hideSpaceLabels)
                Toggle("Hide colored circles on mouse hover", isOn: $prefs.value.hideColoredCircles)
                Toggle("Hide app badges", isOn: $prefs.value.hideAppBadges)
                Toggle("Show the search hint", isOn: $prefs.value.showSearchHint)
            }
            Section("Window Previews & Animations") {
                Toggle("Preview selected window", isOn: $prefs.value.previewSelectedWindow)
                Toggle("Fade in animation of preview", isOn: $prefs.value.previewFadeIn).disabled(!prefs.value.previewSelectedWindow)
                Toggle("Fade out animation of switcher", isOn: $prefs.value.fadeOutAnimation)
                LabeledContent("Apparition delay of switcher") {
                    HStack {
                        Slider(value: $prefs.value.apparitionDelayMs, in: 0...1000, step: 50)
                        Text("\(Int(prefs.value.apparitionDelayMs)) ms").monospacedDigit().frame(width: 64, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { srGranted = context.isGranted(.screenRecording) }
    }
}

struct ExceptionsTab: View {
    @EnvironmentObject var prefs: SwitcherPreferences
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hide some apps from the switcher, or let them keep the shortcuts (useful for VMs and remote desktops). Bundle IDs ending in * match as prefixes.")
                .font(.callout).foregroundStyle(.secondary)
            Table($prefs.value.exceptions, selection: $selection) {
                TableColumn("Bundle ID") { $rule in TextField("e.g. com.example.app", text: $rule.bundleId) }
                    .width(min: 160, ideal: 220)
                TableColumn("Window title contains") { $rule in TextField("e.g. Debug", text: $rule.titleContains) }
                    .width(min: 110, ideal: 140)
                TableColumn("Hide") { $rule in EnumPicker(title: "", value: $rule.hide).labelsHidden() }
                    .width(min: 120, ideal: 150)
                TableColumn("Ignore shortcuts") { $rule in EnumPicker(title: "", value: $rule.ignoreShortcuts).labelsHidden() }
                    .width(min: 120, ideal: 140)
            }
            .frame(minHeight: 240)
            HStack {
                Menu("Add a Running App") {
                    ForEach(runningApps, id: \.self) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "?") { add(app.bundleIdentifier) }
                    }
                }
                .fixedSize()
                Button("Add an App from Disk…") { addFromDisk() }
                Button("Add a Pattern") { add("") }
                Spacer()
                Button("Remove") { prefs.value.exceptions.removeAll { $0.id == selection } }.disabled(selection == nil)
            }
        }
        .padding(20)
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func add(_ bundleId: String?) {
        let rule = ExceptionRule(bundleId: bundleId ?? "", hide: .always)
        prefs.value.exceptions.append(rule)
        selection = rule.id
    }

    private func addFromDisk() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(id)
    }
}

struct GeneralTab: View {
    let context: ModuleContext
    @EnvironmentObject var prefs: SwitcherPreferences

    var body: some View {
        Form {
            Section("Menu Bar") {
                Caption("Window Switcher is in XCast’s menu bar menu and in the launcher (“Switch to Window”).")
            }
            Section("Thumbnails") {
                Toggle("Capture windows in the background", isOn: $prefs.value.captureInBackground)
                Caption("When off, avoids the purple screen-recording indicator and flicker in DRM video. Thumbnails will be less up to date.")
            }
            Section("Permissions") {
                LabeledContent("Accessibility and Screen Recording") {
                    Button("Open Permissions…") { context.host.openPermissions() }
                }
            }
            Section("Settings") {
                HStack {
                    Button("Export Settings…") { exportSettings() }
                    Button("Import Settings…") { importSettings() }
                    Spacer()
                    Button("Reset Settings…", role: .destructive) { resetSettings() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Window Switcher Settings.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try prefs.export(to: url) } catch { NSAlert(error: error).runModal() }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try prefs.importValue(from: url)
            context.host.showHUD("Settings imported", symbol: "square.and.arrow.down")
        } catch {
            let a = NSAlert(error: error)
            a.messageText = "Couldn’t import settings"
            a.runModal()
        }
    }

    private func resetSettings() {
        let a = NSAlert()
        a.messageText = "Reset Window Switcher settings?"
        a.informativeText = "Shortcuts, appearance and exceptions go back to their defaults. You can’t undo this."
        a.addButton(withTitle: "Reset Settings")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        prefs.reset()
    }
}
