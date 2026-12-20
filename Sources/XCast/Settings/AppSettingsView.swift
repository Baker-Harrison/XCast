import AppKit
import Combine
import Darwin
import SwiftUI
import XCastCore
import XCastKit

enum SettingsTab: Hashable {
    case general, snippets, quickLinks, scripts, permissions, about
    case module(String)
    static let builtIn: [SettingsTab] = [.general, .snippets, .quickLinks, .scripts]

    var meta: (title: String, symbol: String, color: Color) {
        switch self {
        case .general: ("General", "gearshape.fill", .gray)
        case .snippets: ("Snippets", "text.quote", .purple)
        case .quickLinks: ("Quick Links", "link", .teal)
        case .scripts: ("Scripts", "terminal.fill", .indigo)
        case .permissions: ("Permissions", "hand.raised.fill", .blue)
        case .about: ("About", "info.circle.fill", .gray)
        case .module(let id): (id, "square.grid.2x2.fill", .accentColor)
        }
    }

    @MainActor func windowTitle(modules: [XCastModule]) -> String {
        if case .module(let id) = self { return modules.first { $0.id == id }?.name ?? id }
        return meta.title
    }
}

@MainActor
final class SettingsState: ObservableObject {
    @Published var tab: SettingsTab = .general
    @Published var selectedSnippetID: UUID?
    @Published var selectedQuickLinkID: UUID?
}

@MainActor
final class SettingsWindowController: NSObject, NSToolbarDelegate {
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var titleCancellable: AnyCancellable?
    private let state = SettingsState()
    private let environment: AppEnvironment
    private let frameAutosaveName: String?

    var currentWindow: NSWindow? { window }
    var currentState: SettingsState { state }

    init(environment: AppEnvironment, frameAutosaveName: String? = "XCastSettingsWindow") {
        self.environment = environment
        self.frameAutosaveName = frameAutosaveName
    }

    isolated deinit {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        titleCancellable?.cancel()
    }

    func show(tab: SettingsTab? = nil, selecting itemID: UUID? = nil, activate: Bool = true) {
        if let tab { state.tab = tab }
        if let itemID {
            if state.tab == .snippets { state.selectedSnippetID = itemID }
            else if state.tab == .quickLinks { state.selectedQuickLinkID = itemID }
        }
        if window == nil { buildWindow() }
        window?.title = state.tab.windowTitle(modules: environment.modules.modules)
        if activate { NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil) }
        else { window?.orderBack(nil) }
    }

    func close() { window?.close() }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? { nil }

    private func buildWindow() {
        let sidebar = NSHostingController(rootView: SettingsSidebarView(registry: environment.modules, state: state))
        sidebar.sizingOptions = []; sidebar.preferredContentSize = NSSize(width: 220, height: 640)
        let detail = NSHostingController(rootView: SettingsDetailView(environment: environment, state: state))
        detail.sizingOptions = []

        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200; sidebarItem.maximumThickness = 260
        sidebarItem.canCollapse = false; sidebarItem.titlebarSeparatorStyle = .none; sidebarItem.holdingPriority = .defaultHigh
        let detailItem = NSSplitViewItem(viewController: detail)
        detailItem.minimumThickness = 600; detailItem.titlebarSeparatorStyle = .line; detailItem.holdingPriority = .defaultLow
        split.splitViewItems = [sidebarItem, detailItem]

        let win = NSWindow(contentViewController: split)
        win.title = state.tab.windowTitle(modules: environment.modules.modules)
        win.titleVisibility = .visible
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.toolbarStyle = .unified
        let toolbar = NSToolbar(identifier: "XCastSettingsToolbar")
        toolbar.delegate = self; toolbar.displayMode = .iconOnly
        win.toolbar = toolbar
        win.setContentSize(NSSize(width: 920, height: 640))
        win.contentMinSize = NSSize(width: 820, height: 540)
        win.isReleasedWhenClosed = false
        win.center()
        if let frameAutosaveName { _ = win.setFrameUsingName(frameAutosaveName); win.setFrameAutosaveName(frameAutosaveName) }
        win.contentView?.layoutSubtreeIfNeeded()
        split.splitView.setPosition(220, ofDividerAt: 0)

        titleCancellable = state.$tab.sink { [weak self, weak win] tab in
            guard let self, let win else { return }
            win.title = tab.windowTitle(modules: self.environment.modules.modules)
        }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = MainThread.observe(NSWindow.willCloseNotification, object: win) { [weak self, weak win] in
            guard let self else { return }
            if let obs = self.closeObserver { NotificationCenter.default.removeObserver(obs); self.closeObserver = nil }
            self.titleCancellable?.cancel(); self.titleCancellable = nil
            MainThread.next { [weak self, weak win] in
                guard let self, let closing = win, self.window === closing, !closing.isVisible else { return }
                closing.toolbar?.delegate = nil; closing.toolbar = nil; closing.contentViewController = nil
                self.window = nil; malloc_zone_pressure_relief(nil, 0)
            }
        }
        window = win
    }
}

struct SettingsSidebarView: View {
    @State private var query = ""
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var state: SettingsState

    private func matches(_ title: String) -> Bool { query.isEmpty || title.localizedCaseInsensitiveContains(query) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find settings", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                }
            }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 9)).padding(10)
            List(selection: Binding(get: { state.tab }, set: { if let v = $0 { state.tab = v } })) {
                Section {
                    ForEach(SettingsTab.builtIn.filter { matches($0 == .general ? "General launcher hotkey search clipboard history login menu bar" : $0.meta.title) }, id: \.self) { tab in
                        row(tab.meta.title, tab.meta.symbol, tab.meta.color).tag(tab)
                    }
                }
                Section("Tools") {
                    ForEach(registry.modules.filter { matches($0.name + " " + $0.summary) }, id: \.id) { m in
                        row(m.name, m.symbol, m.color, dimmed: !registry.enabledIDs.contains(m.id)).tag(SettingsTab.module(m.id))
                    }
                }
                Section {
                    if matches("Permissions privacy accessibility") { row("Permissions", SettingsTab.permissions.meta.symbol, .blue).tag(SettingsTab.permissions) }
                    if matches("About") { row("About", SettingsTab.about.meta.symbol, .gray).tag(SettingsTab.about) }
                }
            }
            .listStyle(.sidebar)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, dimmed: Bool = false) -> some View {
        Label {
            Text(title).font(.system(size: 13)).foregroundStyle(dimmed ? .secondary : .primary)
        } icon: {
            XCastIconBadge(symbol: symbol, color: color, size: 20, monochrome: color == .gray).opacity(dimmed ? 0.45 : 1)
        }
    }
}

struct SettingsDetailView: View {
    let environment: AppEnvironment
    @ObservedObject var state: SettingsState

    var body: some View {
        Group {
            switch state.tab {
            case .general: GeneralSettingsView(environment: environment, settings: environment.settings, clipboard: environment.clipboard)
            case .snippets: SnippetSettingsView(store: environment.snippets, settings: environment.settings, permissions: environment.permissions, host: environment.host, state: state)
            case .quickLinks: QuickLinkSettingsView(store: environment.quickLinks, state: state)
            case .scripts: ScriptSettingsView(settings: environment.settings, scripts: environment.scripts)
            case .permissions: PermissionsSettingsView(registry: environment.modules, permissions: environment.permissions)
            case .about: AboutView(registry: environment.modules, settings: environment.settings)
            case .module(let id):
                if let module = environment.modules.modules.first(where: { $0.id == id }) {
                    ModulePageView(module: module, registry: environment.modules).id(id)
                } else {
                    EmptyEditor(symbol: "square.grid.2x2", title: "Module Not Found", subtitle: "Select another page from the sidebar.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct EmptyEditor: View {
    var symbol = "square.dashed"
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(.tertiary)
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.secondary)
            if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(.tertiary).multilineTextAlignment(.center).frame(maxWidth: 280) }
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.borderedProminent).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ModulePageView: View {
    let module: XCastModule
    @ObservedObject var registry: ModuleRegistry

    var body: some View {
        let enabled = registry.enabledIDs.contains(module.id)
        VStack(spacing: 0) {
            ModulePageHeader(name: module.name, summary: module.summary, symbol: module.symbol, color: module.color,
                             isEnabled: Binding(get: { enabled }, set: { registry.setEnabled(module, $0) }))
            Divider()
            if enabled {
                if let view = module.settingsView() { view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
                else { EmptyEditor(symbol: module.symbol, title: "No Settings") }
            } else {
                EmptyEditor(symbol: "power", title: "\(module.name) is Off", actionTitle: "Turn On \(module.name)") { registry.setEnabled(module, true) }
            }
        }
    }
}

struct AboutView: View {
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var settings: AppSettings

    var body: some View {
        let info = Bundle.main.infoDictionary
        let ver = "Version \(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "0"))"
        ScrollView {
            VStack(spacing: 14) {
                XCastIconBadge(symbol: "command", color: .accentColor, size: 64)
                VStack(spacing: 3) {
                    Text("XCast").font(.system(size: 22, weight: .bold))
                    Text("\(ver) · \(registry.enabledIDs.count)/\(registry.modules.count) modules active").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
                VStack(spacing: 6) {
                    ForEach([(settings.launcherHotKey.displayString, "Open XCast"), ("⌘1 – ⌘7", "Open workspace"), ("↑ ↓", "Navigate"),
                             ("↵ / ⌘↵", "Primary / secondary action"), ("⌘K", "Actions"), ("Esc", "Back / close"), ("⌘,", "Settings")], id: \.1) { keys, desc in
                        HStack { Text(desc).font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); XCastKeyCap(keys) }
                    }
                }
                .padding(14).frame(maxWidth: 320).xcastCard(radius: 10).padding(.top, 8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 44).padding(.horizontal, 24)
        }
    }
}
