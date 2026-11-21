import AppKit
import Combine
import Darwin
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

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private let state = SettingsState()
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    isolated deinit {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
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
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "XCast Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 900, height: 620))
            window.contentMinSize = NSSize(width: 820, height: 520)
            window.isReleasedWhenClosed = false
            window.center()
            if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                                   object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let closeObserver = self.closeObserver {
                        NotificationCenter.default.removeObserver(closeObserver)
                        self.closeObserver = nil
                    }
                    self.window?.contentViewController = nil
                    self.window = nil
                    malloc_zone_pressure_relief(nil, 0)
                }
            }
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
            GeneralSettingsView(environment: environment, settings: settings, clipboard: environment.clipboard)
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
            PermissionsSettingsView(registry: registry, permissions: environment.permissions)
                .navigationTitle("Permissions")
        case .about:
            AboutView(registry: registry)
                .navigationTitle("About")
        case .module(let id):
            if let module = registry.modules.first(where: { m in m.id == id }) {
                ModulePageView(module: module, registry: registry)
                    .id(id)
            }
        }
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
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
