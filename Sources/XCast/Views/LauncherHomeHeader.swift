import SwiftUI
import XCastKit


@MainActor
final class ToolDirectory: LauncherScreen {
    let title = "All Tools"
    let searchPlaceholder = "Find a tool"
    var onUpdate: (() -> Void)?
    let environment: AppEnvironment
    private let root: RootScreen

    init(environment: AppEnvironment) { self.environment = environment; root = RootScreen(environment: environment) }

    static func destinations(_ environment: AppEnvironment) -> [ResultItem] {
        WorkspaceDescriptor.all.compactMap { t in
            guard t.id != "clipboard", environment.modules.module(withID: t.id) != nil else { return nil }
            return ResultItem(id: "tool:" + t.id, title: t.menuTitle, icon: .symbol(t.dockSymbol, t.color), keywords: [t.dockTitle, t.id],
                              actions: [ItemAction("Open", symbol: "arrow.right") { $0.openWorkspace(t.id) }])
        }
    }

    func sections(for query: String) -> [ResultSection] {
        let tools = Self.destinations(environment), builtins = BuiltInCommands.all(environment: environment), moduleCommands = environment.modules.commandItems()
        let collections = builtins.filter { $0.id == "cmd:clipboard-history" || $0.id.hasPrefix("cmd:search-") }
            + moduleCommands.filter { ["module:pdfs:recent", "module:pdfs:sets"].contains($0.id) }
        let ids = Set(collections.map(\.id)), actions = (builtins + moduleCommands).filter { !ids.contains($0.id) }
        if !query.isEmpty {
            return [ResultSection(id: "tools", title: nil, items: RootRanking.rank(tools + collections + actions, query: query, usage: environment.usage))]
        }
        let pinned = root.directorySections()
        return pinned + [ResultSection(id: "tools", title: pinned.isEmpty ? nil : "Tools", items: tools),
                         ResultSection(id: "collections", title: "Library", items: collections),
                         ResultSection(id: "commands", title: "Commands", items: actions)]
    }
}

extension AppEnvironment {
    var pinnedCommandIDs: [String] {
        get { preferences.stringArray(forKey: "launcher.pins") ?? ["cmd:clipboard-history", "tool:capture"] }
        set { preferences.set(newValue, forKey: "launcher.pins") }
    }
}

extension LauncherViewModel {
    var homePins: [String] { environment.pinnedCommandIDs }
    var idleSearch: Bool { isAtRoot && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func togglePin(_ id: String) {
        var pins = homePins
        if pins.contains(id) { pins.removeAll { $0 == id } } else { pins.append(id) }
        environment.pinnedCommandIDs = pins; refresh()
    }

    var presentationSize: CGSize {
        if idleSearch { return LauncherWindowController.searchSize }
        if isAtRoot && !isActionPanelOpen && !isPreviewOpen {
            let h = ListMetrics.contentHeight(of: sections, compact: false) + XCastMetrics.headerHeight
            return CGSize(width: LauncherWindowController.size.width, height: min(LauncherWindowController.size.height, h))
        }
        if let editor = currentScreen.hostedEditor { return editor.preferredSize }
        return switch currentScreen.moduleWorkspace?.id {
        case "focus": CGSize(width: 510, height: 464)
        case "awake": CGSize(width: 462, height: 384)
        case "media": CGSize(width: 340, height: 416)
        case "windows": CGSize(width: 540, height: 390)
        case "capture": CGSize(width: 850, height: 588)
        case "monitor": CGSize(width: 934, height: 638)
        default: (currentScreen.showsDetailPane || currentScreen.layout != .list) ? CGSize(width: 804, height: 536) : LauncherWindowController.size
        }
    }
}
