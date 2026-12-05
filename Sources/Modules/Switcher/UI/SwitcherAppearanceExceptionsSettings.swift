import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCastKit

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String
    var labelWidth: CGFloat = 44

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step)
                Text("\(Int(value))\(suffix)").monospacedDigit().frame(width: labelWidth, alignment: .trailing)
            }
        }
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
                        Text("Without Screen Recording access, the switcher shows app icons instead of thumbnails.").font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Open Permissions…") { context.host.openPermissions() }.controlSize(.small)
                    }
                }
            }
            Section("Appearance") {
                EnumPicker(title: "Size", value: $prefs.value.size, style: .segmented)
                EnumPicker(title: "Theme", value: $prefs.value.theme, style: .segmented)
                EnumPicker(title: "Show titles", value: $prefs.value.titleContent)
                EnumPicker(title: "Title truncation", value: $prefs.value.titleTruncation, style: .segmented)
                EnumPicker(title: "Show on", value: $prefs.value.showOnScreen)
                SliderRow(title: "Max width on screen", value: $prefs.value.maxWidthPercent, range: 20...100, step: 5, suffix: "%")
                SliderRow(title: "Max height on screen", value: $prefs.value.maxHeightPercent, range: 20...100, step: 5, suffix: "%")
                if prefs.value.style == .appIcons {
                    Toggle("Show titles under app icons (otherwise only for the selected one)", isOn: $prefs.value.appIconsShowTitles)
                }
                Toggle("Hide status icons", isOn: $prefs.value.hideStatusIcons).help("Status icons show whether a window is minimized, hidden or fullscreen.")
                Toggle("Hide Space number labels", isOn: $prefs.value.hideSpaceLabels)
                Toggle("Hide colored circles on mouse hover", isOn: $prefs.value.hideColoredCircles)
                Toggle("Hide app badges", isOn: $prefs.value.hideAppBadges)
                Toggle("Show the search hint", isOn: $prefs.value.showSearchHint)
            }
            Section("Window Previews & Animations") {
                Toggle("Preview selected window", isOn: $prefs.value.previewSelectedWindow)
                Toggle("Fade in animation of preview", isOn: $prefs.value.previewFadeIn).disabled(!prefs.value.previewSelectedWindow)
                Toggle("Fade out animation of switcher", isOn: $prefs.value.fadeOutAnimation)
                SliderRow(title: "Apparition delay of switcher", value: $prefs.value.apparitionDelayMs, range: 0...1000, step: 50, suffix: " ms", labelWidth: 64)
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
                TableColumn("Bundle ID") { $rule in TextField("e.g. com.example.app", text: $rule.bundleId) }.width(min: 130, ideal: 185)
                TableColumn("Window title contains") { $rule in TextField("e.g. Debug", text: $rule.titleContains) }.width(min: 95, ideal: 120)
                TableColumn("Hide") { $rule in EnumPicker(title: "", value: $rule.hide).labelsHidden() }.width(min: 105, ideal: 125)
                TableColumn("Ignore shortcuts") { $rule in EnumPicker(title: "", value: $rule.ignoreShortcuts).labelsHidden() }.width(min: 105, ideal: 125)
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
                Button("Remove") {
                    guard let id = selection else { return }
                    selection = nil
                    prefs.value.exceptions.removeAll { $0.id == id }
                }
                .disabled(selection == nil)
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
            Section("Menu Bar") { SwitcherCaption("Window Switcher is in XCast’s menu bar menu and in the launcher (“Switch to Window”).") }
            Section("Thumbnails") {
                Toggle("Capture windows in the background", isOn: $prefs.value.captureInBackground)
                SwitcherCaption("When off, avoids the purple screen-recording indicator and flicker in DRM video. Thumbnails will be less up to date.")
            }
            Section("Permissions") {
                LabeledContent("Accessibility and Screen Recording") { Button("Open Permissions…") { context.host.openPermissions() } }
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
        let p = NSSavePanel(); p.nameFieldStringValue = "Window Switcher Settings.json"; p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try prefs.export(to: url) } catch { NSAlert(error: error).runModal() }
    }

    private func importSettings() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            try prefs.importValue(from: url)
            context.host.showHUD("Settings imported", symbol: "square.and.arrow.down")
        } catch {
            let a = NSAlert(error: error); a.messageText = "Couldn’t import settings"; a.runModal()
        }
    }

    private func resetSettings() {
        let a = NSAlert()
        a.messageText = "Reset Window Switcher settings?"
        a.informativeText = "Shortcuts, appearance and exceptions go back to their defaults. You can’t undo this."
        a.addButton(withTitle: "Reset Settings"); a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn { prefs.reset() }
    }
}
