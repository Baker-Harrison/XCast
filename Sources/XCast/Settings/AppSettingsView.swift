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

    @MainActor
    func windowTitle(modules: [XCastModule]) -> String {
        if case .module(let id) = self {
            return modules.first(where: { $0.id == id })?.name ?? id
        }
        return title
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
            rootView: SettingsDetailView(
                environment: environment,
                settings: environment.settings,
                snippets: environment.snippets,
                quickLinks: environment.quickLinks,
                scripts: environment.scripts,
                registry: environment.modules,
                state: state
            )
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
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var state: SettingsState

    private var selection: Binding<SettingsTab?> {
        Binding(
            get: { state.tab },
            set: { newValue in
                if let newValue { state.tab = newValue }
            }
        )
    }

    var body: some View {
        List(selection: selection) {
            Section {
                ForEach(SettingsTab.builtIn, id: \.self) { tab in
                    SidebarLabel(title: tab.title, symbol: tab.symbol, color: tab.color)
                        .tag(tab)
                }
            }
            Section("Modules") {
                ForEach(registry.modules, id: \.id) { module in
                    let info = (module.id, module.name, module.symbol, module.color)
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
        .listStyle(.sidebar)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SettingsDetailView: View {
    let environment: AppEnvironment
    @ObservedObject var settings: AppSettings
    @ObservedObject var snippets: SnippetStore
    @ObservedObject var quickLinks: QuickLinkStore
    @ObservedObject var scripts: ScriptCommandStore
    @ObservedObject var registry: ModuleRegistry
    @ObservedObject var state: SettingsState

    var body: some View {
        Group {
            switch state.tab {
            case .general:
                GeneralSettingsView(environment: environment, settings: settings, clipboard: environment.clipboard)
            case .snippets:
                SnippetSettingsView(store: snippets, settings: settings, permissions: environment.permissions,
                                    host: environment.host, state: state)
            case .quickLinks:
                QuickLinkSettingsView(store: quickLinks, state: state)
            case .scripts:
                ScriptSettingsView(settings: settings, scripts: scripts)
            case .permissions:
                PermissionsSettingsView(registry: registry, permissions: environment.permissions)
            case .about:
                AboutView(registry: registry, settings: settings)
            case .module(let id):
                if let module = registry.modules.first(where: { $0.id == id }) {
                    ModulePageView(module: module, registry: registry)
                        .id(id)
                } else {
                    EmptyEditor(symbol: "square.grid.2x2", title: "Module Not Found",
                                subtitle: "Select another page from the sidebar.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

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

struct EmptyEditor: View {
    var symbol: String = "square.dashed"
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
