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

/// Window Switcher's page in XCast Settings.
struct SwitcherSettingsView: View {
    var body: some View {
        SettingsTabs([
            SettingsPane("Controls") { ControlsTab() },
            SettingsPane("Appearance") { AppearanceTab() },
            SettingsPane("Exceptions") { ExceptionsTab() },
            SettingsPane("General") { GeneralTab() },
        ])
    }
}

private struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

// MARK: - Controls

struct ControlsTab: View {
    @ObservedObject var prefs = Preferences.shared
    @State private var selected = 0

    var body: some View {
        Form {
            Section {
                HStack {
                    Picker("", selection: $selected) {
                        ForEach(prefs.s.shortcuts.indices, id: \.self) { i in Text("Shortcut \(i + 1)").tag(i) }
                        Text("Gesture").tag(-1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Button { addShortcut() } label: { Image(systemName: "plus") }
                        .disabled(prefs.s.shortcuts.count >= Preferences.maxShortcuts)
                        .help("Up to 9 shortcuts")
                    Button { removeShortcut() } label: { Image(systemName: "minus") }
                        .disabled(prefs.s.shortcuts.count <= 1 || selected < 0)
                }
                Caption("Give different groups of windows their own shortcuts.")
            } header: {
                Text("Shortcuts")
            }
            if selected == -1 {
                GestureSection()
            } else if prefs.s.shortcuts.indices.contains(selected) {
                ShortcutSection(index: selected)
            }
            AdditionalControls()
        }
        .formStyle(.grouped)
        .onChange(of: prefs.s.shortcuts.count) { _, n in if selected >= n { selected = n - 1 } }
    }

    private func addShortcut() {
        var sc = ShortcutConfig()
        sc.holdModifiers = prefs.s.shortcuts.first?.holdModifiers ?? sc.holdModifiers
        sc.nextKey = .unset
        prefs.s.shortcuts.append(sc)
        selected = prefs.s.shortcuts.count - 1
    }

    private func removeShortcut() {
        guard prefs.s.shortcuts.indices.contains(selected), prefs.s.shortcuts.count > 1 else { return }
        prefs.s.shortcuts.remove(at: selected)
        selected = max(0, selected - 1)
    }
}

struct ShortcutSection: View {
    @ObservedObject var prefs = Preferences.shared
    let index: Int

    private var sc: Binding<ShortcutConfig> { $prefs.s.shortcuts[index] }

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
        let s = prefs.s.shortcuts[index]
        return s.holdFlags == .command && (s.nextKey.keyCode == KeyCode.tab || s.nextKey.keyCode == KeyCode.grave)
    }

    private var conflictMessage: String? {
        let me = prefs.s.shortcuts[index]
        guard me.nextKey.isSet else { return "Set a key to enable this shortcut." }
        for (i, other) in prefs.s.shortcuts.enumerated() where i != index && other.enabled {
            if other.holdFlags == me.holdFlags && other.nextKey == me.nextKey { return "Shortcut already assigned to: Shortcut \(i + 1)" }
        }
        if me.holdFlags == [.command, .option] && me.nextKey.keyCode == KeyCode.escape {
            return "macOS reserves ⌘⌥⎋ for Force Quit, so it can’t be used here."
        }
        return nil
    }
}

struct GestureSection: View {
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        Section("Trackpad Gesture") {
            EnumPicker(title: "Trigger", value: $prefs.s.gesture)
            Toggle("Trackpad haptic feedback", isOn: $prefs.s.hapticFeedback)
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
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        Section {
            LabeledContent("Select previous window") { ModifierRecorder(modifiers: $prefs.s.previousModifiers).frame(width: 110, height: 24) }
            recorder("Focus selected window", $prefs.s.focusKey)
            recorder("Cancel", $prefs.s.cancelKey)
            recorder("Search", $prefs.s.searchKey)
            recorder("Close window", $prefs.s.closeKey)
            recorder("Minimize/Deminimize window", $prefs.s.minimizeKey)
            recorder("Fullscreen/Defullscreen window", $prefs.s.fullscreenKey)
            recorder("Hide/Show app", $prefs.s.hideKey)
            recorder("Quit app", $prefs.s.quitKey)
        } header: {
            Text("While the Switcher Is Open")
        } footer: {
            Caption("Keys are pressed while holding the shortcut’s modifiers. Click a field, then press ⌫ to clear it.")
        }
        Section("Additional Controls") {
            Toggle("Select windows using arrow keys", isOn: $prefs.s.arrowKeysEnabled)
            Toggle("Select windows using vim keys (h j k l)", isOn: $prefs.s.vimKeysEnabled)
            if prefs.s.vimKeysEnabled && [KeyCode.h, KeyCode.j, KeyCode.k, KeyCode.l].contains(prefs.s.hideKey.keyCode) && prefs.s.hideKey.flags.isEmpty {
                Text("Vim keys already assigned to other actions: Hide/Show app (vim keys take priority)").font(.caption).foregroundStyle(.orange)
            }
            Toggle("Select windows on mouse hover", isOn: $prefs.s.mouseHoverEnabled)
            EnumPicker(title: "Cursor follows focus", value: $prefs.s.cursorFollowsFocus)
        }
    }

    private func recorder(_ title: String, _ combo: Binding<KeyCombo>) -> some View {
        LabeledContent(title) { KeyRecorder(combo: combo).frame(width: 110, height: 24) }
    }
}

// MARK: - Appearance

struct AppearanceTab: View {
    @ObservedObject var prefs = Preferences.shared
    @State private var srGranted = ThumbnailService.hasPermission

    var body: some View {
        Form {
            Section("Style") {
                HStack(spacing: 16) {
                    ForEach(Array(SwitcherStyle.allCases), id: \.self) { style in
                        Button { prefs.s.style = style } label: {
                            VStack {
                                Image(systemName: style.symbol).font(.system(size: 30)).frame(width: 96, height: 52)
                                Text(style.label)
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(prefs.s.style == style ? Color.accentColor.opacity(0.2) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(prefs.s.style == style ? Color.accentColor : Color.secondary.opacity(0.3)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                if !srGranted && prefs.s.style == .thumbnails {
                    HStack {
                        Text("Without Screen Recording access, the switcher shows app icons instead of thumbnails.")
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Open Permissions…") { XCastHost.openPermissions() }
                    }
                }
            }
            Section("Appearance") {
                EnumPicker(title: "Size", value: $prefs.s.size, style: .segmented)
                EnumPicker(title: "Theme", value: $prefs.s.theme, style: .segmented)
                EnumPicker(title: "Show titles", value: $prefs.s.titleContent)
                EnumPicker(title: "Title truncation", value: $prefs.s.titleTruncation, style: .segmented)
                EnumPicker(title: "Show on", value: $prefs.s.showOnScreen)
                LabeledContent("Max width on screen") {
                    HStack { Slider(value: $prefs.s.maxWidthPercent, in: 20...100, step: 5); Text("\(Int(prefs.s.maxWidthPercent))%").monospacedDigit().frame(width: 44, alignment: .trailing) }
                }
                LabeledContent("Max height on screen") {
                    HStack { Slider(value: $prefs.s.maxHeightPercent, in: 20...100, step: 5); Text("\(Int(prefs.s.maxHeightPercent))%").monospacedDigit().frame(width: 44, alignment: .trailing) }
                }
                if prefs.s.style == .appIcons {
                    Toggle("Show titles under app icons (otherwise only for the selected one)", isOn: $prefs.s.appIconsShowTitles)
                }
                Toggle("Hide status icons", isOn: $prefs.s.hideStatusIcons)
                    .help("Status icons show whether a window is minimized, hidden or fullscreen.")
                Toggle("Hide Space number labels", isOn: $prefs.s.hideSpaceLabels)
                Toggle("Hide colored circles on mouse hover", isOn: $prefs.s.hideColoredCircles)
                Toggle("Hide app badges", isOn: $prefs.s.hideAppBadges)
                Toggle("Show the search hint", isOn: $prefs.s.showSearchHint)
            }
            Section("Window Previews & Animations") {
                Toggle("Preview selected window", isOn: $prefs.s.previewSelectedWindow)
                Toggle("Fade in animation of preview", isOn: $prefs.s.previewFadeIn).disabled(!prefs.s.previewSelectedWindow)
                Toggle("Fade out animation of switcher", isOn: $prefs.s.fadeOutAnimation)
                LabeledContent("Apparition delay of switcher") {
                    HStack {
                        Slider(value: $prefs.s.apparitionDelayMs, in: 0...1000, step: 50)
                        Text("\(Int(prefs.s.apparitionDelayMs)) ms").monospacedDigit().frame(width: 64, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { srGranted = ThumbnailService.hasPermission }
    }
}

// MARK: - Exceptions

struct ExceptionsTab: View {
    @ObservedObject var prefs = Preferences.shared
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hide some apps from the switcher, or let them keep the shortcuts (useful for VMs and remote desktops). Bundle IDs ending in * match as prefixes.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Table($prefs.s.exceptions, selection: $selection) {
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
                Button("Remove") { prefs.s.exceptions.removeAll { $0.id == selection } }.disabled(selection == nil)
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
        prefs.s.exceptions.append(rule)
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

// MARK: - General

struct GeneralTab: View {
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        Form {
            Section("Menu Bar") {
                EnumPicker(title: "Separate menu bar icon", value: $prefs.s.menubarIcon)
                Caption("Window Switcher is always in XCast’s menu bar menu and in the launcher (“Switch to Window”).")
            }
            Section("Thumbnails") {
                Toggle("Capture windows in the background", isOn: $prefs.s.captureInBackground)
                Caption("When off, avoids the purple screen-recording indicator and flicker in DRM video. Thumbnails will be less up to date.")
            }
            Section("Permissions") {
                LabeledContent("Accessibility and Screen Recording") {
                    Button("Open Permissions…") { XCastHost.openPermissions() }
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
            try prefs.importSettings(from: url)
            XCastHost.showHUD("Settings imported", "square.and.arrow.down")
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
