import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

enum SettingsTab: Hashable {
    case general, snippets, quickLinks, scripts, permissions, about
    case module(String)

    static let builtIn: [SettingsTab] = [.general, .snippets, .quickLinks, .scripts]

    var title: String {
        switch self {
        case .general: return "General"
        case .snippets: return "Snippets"
        case .quickLinks: return "Quick Links"
        case .scripts: return "Scripts"
        case .permissions: return "Permissions"
        case .about: return "About"
        case .module(let id): return id
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .snippets: return "text.quote"
        case .quickLinks: return "link"
        case .scripts: return "terminal.fill"
        case .permissions: return "hand.raised.fill"
        case .about: return "info.circle.fill"
        case .module: return "square.grid.2x2.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: return .gray
        case .snippets: return .purple
        case .quickLinks: return .teal
        case .scripts: return .indigo
        case .permissions: return .blue
        case .about: return .gray
        case .module: return .accentColor
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var tab: SettingsTab? = .general
}

/// Hosts the settings window.
final class SettingsWindowController {
    private var window: NSWindow?
    private let state = SettingsState()
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { state.tab = tab }
        if window == nil {
            let root = SettingsView(environment: environment,
                                    settings: environment.settings,
                                    snippets: environment.snippets,
                                    quickLinks: environment.quickLinks,
                                    scripts: environment.scripts,
                                    registry: environment.modules,
                                    state: state)
            let hosting = NSHostingController(rootView: root)
            // The window sizes itself; letting SwiftUI drive the window size from its content
            // makes grouped Forms re-lay out in a loop.
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "XCast Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 900, height: 620))
            window.contentMinSize = NSSize(width: 820, height: 520)
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    let environment: AppEnvironment
    @ObservedObject var settings: AppSettings
    @ObservedObject var snippets: SnippetStore
    @ObservedObject var quickLinks: QuickLinkStore
    @ObservedObject var scripts: ScriptCommandStore
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var state: SettingsState

    var body: some View {
        NavigationSplitView {
            List(selection: $state.tab) {
                Section {
                    ForEach(SettingsTab.builtIn, id: \.self) { tab in
                        SidebarLabel(title: tab.title, symbol: tab.symbol, color: tab.color).tag(tab)
                    }
                }
                Section("Modules") {
                    ForEach(registry.modules, id: \.id) { module in
                        let info = MainActor.assumeIsolated { (module.id, module.name, module.symbol, module.color) }
                        SidebarLabel(title: info.1, symbol: info.2, color: info.3,
                                     dimmed: !registry.enabledIDs.contains(info.0))
                            .tag(SettingsTab.module(info.0))
                    }
                }
                Section {
                    SidebarLabel(title: "Permissions", symbol: SettingsTab.permissions.symbol, color: .blue)
                        .tag(SettingsTab.permissions)
                    SidebarLabel(title: "About", symbol: SettingsTab.about.symbol, color: .gray)
                        .tag(SettingsTab.about)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(minWidth: 820, minHeight: 520)
    }

    @ViewBuilder
    private var detail: some View {
        switch state.tab ?? .general {
        case .general:
            GeneralSettingsView(settings: settings, clipboard: environment.clipboard)
                .navigationTitle("General")
        case .snippets:
            SnippetSettingsView(store: snippets, settings: settings).padding(20)
                .navigationTitle("Snippets")
        case .quickLinks:
            QuickLinkSettingsView(store: quickLinks).padding(20)
                .navigationTitle("Quick Links")
        case .scripts:
            ScriptSettingsView(settings: settings, scripts: scripts).padding(20)
                .navigationTitle("Scripts")
        case .permissions:
            PermissionsSettingsView(registry: registry)
                .navigationTitle("Permissions")
        case .about:
            AboutView(registry: registry)
                .navigationTitle("About")
        case .module(let id):
            if let module = registry.modules.first(where: { m in MainActor.assumeIsolated { m.id } == id }) {
                ModulePageView(module: module, registry: registry)
                    .id(id)
            }
        }
    }
}

/// A sidebar row with a small coloured icon, like System Settings.
struct SidebarLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var dimmed = false

    var body: some View {
        Label {
            Text(title).foregroundStyle(dimmed ? .secondary : .primary)
        } icon: {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(color.gradient)
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 22, height: 22)
            .opacity(dimmed ? 0.45 : 1)
        }
    }
}

// MARK: - General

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

/// Click, then press a key combination.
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
            if event.keyCode == 53 { // Escape cancels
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

// MARK: - Snippets

struct SnippetSettingsView: View {
    @ObservedObject var store: SnippetStore
    @ObservedObject var settings: AppSettings
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Expand snippet keywords as I type (requires Accessibility)", isOn: $settings.snippetExpansionEnabled)

            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(store.snippets) { snippet in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snippet.name.isEmpty ? "Untitled" : snippet.name)
                                if !snippet.keyword.isEmpty {
                                    Text(snippet.keyword).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tag(snippet.id)
                        }
                    }
                    .listStyle(.bordered(alternatesRowBackgrounds: false))
                    ListButtons(add: {
                        selection = store.add().id
                    }, remove: {
                        guard let id = selection else { return }
                        selection = nil
                        store.delete(id: id)
                    }, canRemove: selection != nil)
                }
                .frame(width: 220)

                if let index = store.snippets.firstIndex(where: { $0.id == selection }) {
                    SnippetEditor(snippet: $store.snippets[index])
                } else {
                    EmptyEditor(text: "Select a snippet or press + to create one")
                }
            }
        }
        .onAppear {
            if selection == nil { selection = store.snippets.last?.id }
        }
    }
}

struct SnippetEditor: View {
    @Binding var snippet: Snippet

    var body: some View {
        Form {
            TextField("Name", text: $snippet.name)
            TextField("Keyword", text: $snippet.keyword, prompt: Text("e.g. ;sig"))
            VStack(alignment: .leading, spacing: 4) {
                Text("Text")
                TextEditor(text: $snippet.text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.15)))
            }
            Text("Placeholders: {date} {time} {datetime} {day} {date:yyyy-MM-dd} {clipboard} {uuid} {cursor}")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Quick Links

struct QuickLinkSettingsView: View {
    @ObservedObject var store: QuickLinkStore
    @State private var selection: UUID?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.links) { link in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.name.isEmpty ? "Untitled" : link.name)
                            if !link.keyword.isEmpty {
                                Text(link.keyword).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tag(link.id)
                    }
                    .onMove { from, to in store.links.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: false))
                ListButtons(add: {
                    selection = store.add().id
                }, remove: {
                    guard let id = selection else { return }
                    selection = nil
                    store.delete(id: id)
                }, canRemove: selection != nil)
            }
            .frame(width: 220)

            if let index = store.links.firstIndex(where: { $0.id == selection }) {
                QuickLinkEditor(link: $store.links[index])
            } else {
                EmptyEditor(text: "Select a quick link or press + to create one")
            }
        }
        .onAppear {
            if selection == nil { selection = store.links.first?.id }
        }
    }
}

struct QuickLinkEditor: View {
    @Binding var link: QuickLink

    var body: some View {
        Form {
            TextField("Name", text: $link.name)
            TextField("Keyword", text: $link.keyword, prompt: Text("e.g. gh"))
            TextField("URL", text: $link.urlTemplate, prompt: Text("https://example.com/search?q={query}"))
            Text("Use {query} where the search text should go. Type “keyword text” in XCast to open it directly. File paths and app URL schemes work too.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Scripts

struct ScriptSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var scripts: ScriptCommandStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Script Commands")
                .font(.headline)
            Text("Any script in this folder with an `@xcast.title` comment becomes a command. Existing `@raycast.*` script commands work as-is.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Folder", text: $settings.scriptDirectoryPath)
                    .textFieldStyle(.roundedBorder)
                Button("Choose…") { chooseFolder() }
                Button("Open") {
                    scripts.prepareDirectory()
                    NSWorkspace.shared.open(scripts.directory)
                }
                Button("Reload") { scripts.reload() }
            }
            List(scripts.commands) { command in
                HStack {
                    Text(command.icon ?? "⚙️")
                    VStack(alignment: .leading) {
                        Text(command.title)
                        Text((command.path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(command.mode.rawValue).font(.caption).foregroundStyle(.secondary)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
        .onAppear { scripts.reload() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = scripts.directory
        if panel.runModal() == .OK, let url = panel.url {
            settings.scriptDirectoryPath = url.path
            scripts.reload()
        }
    }
}

// MARK: - Modules

/// A module's page: what it is, an on/off switch, then its own settings.
struct ModulePageView: View {
    let module: XCastModule
    @ObservedObject var registry: ModuleRegistry

    var body: some View {
        let info = MainActor.assumeIsolated { (module.id, module.name, module.summary, module.symbol, module.color) }
        let enabled = registry.enabledIDs.contains(info.0)
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(info.4.gradient)
                    Image(systemName: info.3).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.1).font(.system(size: 17, weight: .semibold))
                    Text(info.2).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Toggle("", isOn: Binding(get: { enabled }, set: { registry.setEnabled(module, $0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .help(enabled ? "Turn \(info.1) off" : "Turn \(info.1) on")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            Divider()
            if enabled {
                if let view = MainActor.assumeIsolated({ module.settingsView() }) {
                    view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    Text("No settings.").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "power").font(.system(size: 26)).foregroundStyle(.tertiary)
                    Text("\(info.1) is off").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    Text("Its commands, menu items and shortcuts are gone until you turn it back on.")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(info.1)
    }
}

// MARK: - Permissions

/// Every permission XCast and its enabled modules use, in one place.
struct PermissionsSettingsView: View {
    @ObservedObject var registry: ModuleRegistry
    @State private var tick = 0

    private struct Need: Identifiable {
        let permission: Permission
        var reasons: [(who: String, why: String, required: Bool)]
        var id: String { permission.rawValue }
    }

    private var needs: [Need] {
        var byPermission: [Permission: Need] = [
            .accessibility: Need(permission: .accessibility,
                                 reasons: [("XCast", "Paste into apps, manage windows and expand snippets.", true)])
        ]
        MainActor.assumeIsolated {
            for module in registry.active {
                for p in module.permissions {
                    byPermission[p.permission, default: Need(permission: p.permission, reasons: [])]
                        .reasons.append((module.name, p.reason, p.required))
                }
            }
        }
        return Permission.allCases.compactMap { byPermission[$0] }
    }

    var body: some View {
        Form {
            Section {
                ForEach(needs) { need in
                    PermissionRow(permission: need.permission, reasons: need.reasons, tick: tick)
                }
            } footer: {
                Text("Only permissions used by modules that are turned on are listed. This page updates by itself when you change something in System Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // Permissions change in System Settings, so re-check when XCast comes back to the front,
        // plus a slow tick while this page is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in tick &+= 1 }
        .onReceive(Timer.publish(every: 3, tolerance: 1, on: .main, in: .common).autoconnect()) { _ in tick &+= 1 }
    }
}

private struct PermissionRow: View {
    let permission: Permission
    let reasons: [(who: String, why: String, required: Bool)]
    let tick: Int

    private var help: String {
        var text = "Turn on XCast in System Settings → Privacy & Security → \(permission.title)."
        if permission.needsRelaunchAfterGranting { text += " Then relaunch XCast: macOS applies it on restart." }
        if permission.canReset { text += " If it’s already on and this still says Off, the switch belongs to an older copy of XCast: click Reset, then allow it again." }
        return text
    }

    var body: some View {
        let status = MainActor.assumeIsolated { permission.status }
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blue.gradient)
                Image(systemName: permission.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(permission.title).font(.system(size: 13, weight: .semibold))
                ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                    (Text(reason.who).fontWeight(.medium) + Text(" – \(reason.why)\(reason.required ? "" : " (optional)")"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if status == .denied {
                    Text(help)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    HStack(spacing: 8) {
                        Button("Open System Settings") { permission.openSystemSettings() }
                        if permission.canReset {
                            Button("Reset") { MainActor.assumeIsolated { permission.reset() } }
                                .help("Removes XCast from this list in System Settings and asks again")
                        }
                        if permission.needsRelaunchAfterGranting {
                            Button("Relaunch XCast") { MainActor.assumeIsolated { Permission.relaunch() } }
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 12)
            switch status {
            case .granted:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 12, weight: .medium))
            case .denied:
                Label("Off", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 12, weight: .medium))
            case .notDetermined:
                Button("Allow…") { MainActor.assumeIsolated { permission.request() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 3)
        .id(tick)
    }
}

// MARK: - About

struct AboutView: View {
    @ObservedObject var registry: ModuleRegistry

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "command")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(width: 96, height: 96)
            Text("XCast").font(.system(size: 26, weight: .bold))
            Text(version).foregroundStyle(.secondary)
            Text("A fast, keyboard-first launcher for macOS.")
            Text("\(registry.enabledIDs.count) of \(registry.modules.count) modules on")
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                shortcut("⌥Space", "Open XCast (configurable)")
                shortcut("↑ ↓", "Move selection")
                shortcut("↵ / ⌘↵", "Primary / secondary action")
                shortcut("⌘K", "Show all actions")
                shortcut("Esc", "Go back / close")
                shortcut("⌘,", "Settings")
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func shortcut(_ keys: String, _ description: String) -> some View {
        HStack {
            Text(keys).font(.system(size: 12, weight: .semibold, design: .monospaced)).frame(width: 90, alignment: .trailing)
            Text(description).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Shared

struct ListButtons: View {
    let add: () -> Void
    let remove: () -> Void
    let canRemove: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 24, height: 20) }
            Button(action: remove) { Image(systemName: "minus").frame(width: 24, height: 20) }
                .disabled(!canRemove)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(4)
    }
}

struct EmptyEditor: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
