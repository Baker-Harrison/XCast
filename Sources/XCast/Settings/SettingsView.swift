import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, snippets, quickLinks, scripts, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .snippets: return "Snippets"
        case .quickLinks: return "Quick Links"
        case .scripts: return "Scripts"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .snippets: return "text.quote"
        case .quickLinks: return "link"
        case .scripts: return "terminal"
        case .about: return "info.circle"
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var tab: SettingsTab = .general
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
                                    state: state)
            let hosting = NSHostingController(rootView: root)
            let window = NSWindow(contentViewController: hosting)
            window.title = "XCast Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(NSSize(width: 760, height: 520))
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
    @ObservedObject var state: SettingsState

    var body: some View {
        TabView(selection: $state.tab) {
            GeneralSettingsView(settings: settings, clipboard: environment.clipboard)
                .tabItem { Label(SettingsTab.general.title, systemImage: SettingsTab.general.symbol) }
                .tag(SettingsTab.general)
            SnippetSettingsView(store: snippets, settings: settings)
                .tabItem { Label(SettingsTab.snippets.title, systemImage: SettingsTab.snippets.symbol) }
                .tag(SettingsTab.snippets)
            QuickLinkSettingsView(store: quickLinks)
                .tabItem { Label(SettingsTab.quickLinks.title, systemImage: SettingsTab.quickLinks.symbol) }
                .tag(SettingsTab.quickLinks)
            ScriptSettingsView(settings: settings, scripts: scripts)
                .tabItem { Label(SettingsTab.scripts.title, systemImage: SettingsTab.scripts.symbol) }
                .tag(SettingsTab.scripts)
            AboutView()
                .tabItem { Label(SettingsTab.about.title, systemImage: SettingsTab.about.symbol) }
                .tag(SettingsTab.about)
        }
        .padding(20)
        .frame(width: 760, height: 520)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardMonitor
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var accessibilityGranted = Permissions.isAccessibilityTrusted
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("XCast Hotkey") {
                    HotKeyRecorder(combo: $settings.launcherHotKey)
                }
                Toggle("Launch XCast at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in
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

            Section("Permissions") {
                HStack {
                    Image(systemName: accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(accessibilityGranted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility")
                        Text("Needed to paste into apps, manage windows and expand snippets.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !accessibilityGranted {
                        Button("Grant Access…") {
                            Permissions.requestAccessibility()
                            Permissions.openAccessibilitySettings()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            accessibilityGranted = Permissions.isAccessibilityTrusted
        }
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

// MARK: - About

struct AboutView: View {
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
