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

    var title: String { meta.title }
    var symbol: String { meta.symbol }
    var color: Color { meta.color }

    private var meta: (title: String, symbol: String, color: Color) {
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

    @MainActor
    func windowTitle(modules: [XCastModule]) -> String {
        if case .module(let id) = self { return modules.first(where: { $0.id == id })?.name ?? id }
        return title
    }
}

@MainActor
final class SettingsState: ObservableObject {
    @Published var tab: SettingsTab = .general
    @Published var selectedSnippetID: UUID?
    @Published var selectedQuickLinkID: UUID?
}

@MainActor
private final class SettingsToolbarDelegate: NSObject, NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard itemIdentifier == .sidebarTrackingSeparator else { return nil }
        return nil
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var titleCancellable: AnyCancellable?
    private var toolbarDelegate: SettingsToolbarDelegate?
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
            switch state.tab {
            case .snippets: state.selectedSnippetID = itemID
            case .quickLinks: state.selectedQuickLinkID = itemID
            default: break
            }
        }
        if window == nil {
            buildWindow()
        }
        window?.title = state.tab.windowTitle(modules: environment.modules.modules)
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderBack(nil)
        }
    }

    func close() {
        window?.close()
    }

    private func buildWindow() {
        let sidebarHosting = NSHostingController(
            rootView: SettingsSidebarView(registry: environment.modules, state: state)
        )
        sidebarHosting.sizingOptions = []
        sidebarHosting.preferredContentSize = NSSize(width: 220, height: 640)

        let detailHosting = NSHostingController(
            rootView: SettingsDetailView(environment: environment, state: state)
        )
        detailHosting.sizingOptions = []

        let splitController = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHosting)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 260
        sidebarItem.canCollapse = false
        sidebarItem.titlebarSeparatorStyle = .none
        sidebarItem.holdingPriority = .defaultHigh

        let detailItem = NSSplitViewItem(viewController: detailHosting)
        detailItem.minimumThickness = 600
        detailItem.titlebarSeparatorStyle = .line
        detailItem.holdingPriority = .defaultLow

        splitController.splitViewItems = [sidebarItem, detailItem]

        let window = NSWindow(contentViewController: splitController)
        window.title = state.tab.windowTitle(modules: environment.modules.modules)
        window.titleVisibility = .visible
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified

        let delegate = SettingsToolbarDelegate()
        let toolbar = NSToolbar(identifier: "XCastSettingsToolbar")
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        self.toolbarDelegate = delegate

        window.setContentSize(NSSize(width: 920, height: 640))
        window.contentMinSize = NSSize(width: 820, height: 540)
        window.isReleasedWhenClosed = false
        window.center()
        if let frameAutosaveName {
            _ = window.setFrameUsingName(frameAutosaveName)
            window.setFrameAutosaveName(frameAutosaveName)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        splitController.splitView.setPosition(220, ofDividerAt: 0)

        titleCancellable = state.$tab
            .sink { [weak self, weak window] tab in
                guard let self, let window else { return }
                window.title = tab.windowTitle(modules: self.environment.modules.modules)
            }

        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                               object: window, queue: .main) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let closeObserver = self.closeObserver {
                    NotificationCenter.default.removeObserver(closeObserver)
                    self.closeObserver = nil
                }
                self.titleCancellable?.cancel()
                self.titleCancellable = nil
                MainThread.next { [weak self, weak window] in
                    guard let self, let closing = window, self.window === closing, !closing.isVisible else { return }
                    closing.toolbar?.delegate = nil
                    closing.toolbar = nil
                    closing.contentViewController = nil
                    self.toolbarDelegate = nil
                    self.window = nil
                    malloc_zone_pressure_relief(nil, 0)
                }
            }
        }
        self.window = window
    }
}

struct SettingsSidebarView: View {
    @State private var query = ""

    private func matches(_ title: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
    }

    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var state: SettingsState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find settings", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear")
                }
            }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 9)).padding(10)
            List(selection: Binding(get: { state.tab }, set: { if let v = $0 { state.tab = v } })) {
                Section {
                    ForEach(SettingsTab.builtIn.filter { matches($0 == .general ? "General launcher hotkey search clipboard history login menu bar" : $0.title) }, id: \.self) { tab in
                        SidebarLabel(title: tab.title, symbol: tab.symbol, color: tab.color).tag(tab)
                    }
                }
                Section("Tools") {
                    ForEach(registry.modules.filter { matches($0.name + " " + $0.summary) }, id: \.id) { m in
                        SidebarLabel(title: m.name, symbol: m.symbol, color: m.color, dimmed: !registry.enabledIDs.contains(m.id))
                            .tag(SettingsTab.module(m.id))
                    }
                }
                Section {
                    if matches("Permissions privacy accessibility") { SidebarLabel(title: "Permissions", symbol: SettingsTab.permissions.symbol, color: .blue).tag(SettingsTab.permissions) }
                    if matches("About") { SidebarLabel(title: "About", symbol: SettingsTab.about.symbol, color: .gray).tag(SettingsTab.about) }
                }
            }
            .listStyle(.sidebar)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SettingsDetailView: View {
    let environment: AppEnvironment
    @ObservedObject var state: SettingsState

    var body: some View {
        Group {
            switch state.tab {
            case .general: GeneralSettingsView(environment: environment, settings: environment.settings, clipboard: environment.clipboard)
            case .snippets: SnippetSettingsView(store: environment.snippets, settings: environment.settings,
                                                permissions: environment.permissions, host: environment.host, state: state)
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

struct SidebarLabel: View {
    let title: String; let symbol: String; let color: Color; var dimmed = false

    var body: some View {
        Label {
            Text(title).font(.system(size: 13)).foregroundStyle(dimmed ? .secondary : .primary)
        } icon: {
            XCastIconBadge(symbol: symbol, color: color, size: 20, monochrome: color == .gray).opacity(dimmed ? 0.45 : 1)
        }
    }
}

struct EmptyEditor: View {
    var symbol: String = "square.dashed"
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(.tertiary)
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.secondary)
            if let subtitle {
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center).frame(maxWidth: 280)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent).controlSize(.regular).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
