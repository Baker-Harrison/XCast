import SwiftUI
import XCastKit

struct WorkspaceDockItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let activity: ModuleLivePill?
}

@MainActor
final class ToolDirectory: LauncherScreen {
    let title = "All Tools"
    let searchPlaceholder = "Find a tool"
    var onUpdate: (() -> Void)?
    let environment: AppEnvironment

    private let root: RootScreen

    init(environment: AppEnvironment) {
        self.environment = environment
        root = RootScreen(environment: environment)
    }

    static func destinations(_ environment: AppEnvironment) -> [ResultItem] {
        WorkspaceDescriptor.all.compactMap { tool in
            guard tool.id != "clipboard", environment.modules.module(withID: tool.id) != nil else { return nil }
            return ResultItem(id: "tool:" + tool.id, title: tool.menuTitle, icon: .symbol(tool.dockSymbol, tool.color),
                              keywords: [tool.dockTitle, tool.id], actions: [
                                ItemAction("Open", symbol: "arrow.right") { $0.openWorkspace(tool.id) }
                              ])
        }
    }

    func sections(for query: String) -> [ResultSection] {
        let tools = Self.destinations(environment)
        let builtins = BuiltInCommands.all(environment: environment)
        let moduleCommands = environment.modules.commandItems()
        let collections = builtins.filter { $0.id == "cmd:clipboard-history" || $0.id.hasPrefix("cmd:search-") }
            + moduleCommands.filter { ["module:pdfs:recent", "module:pdfs:sets"].contains($0.id) }
        let ids = Set(collections.map(\.id))
        let actions = (builtins + moduleCommands).filter { !ids.contains($0.id) }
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

    func togglePin(_ id: String) {
        var pins = homePins
        if pins.contains(id) { pins.removeAll { $0 == id } }
        else { pins.append(id) }
        environment.pinnedCommandIDs = pins
        refresh()
    }

    var idleSearch: Bool { isAtRoot && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var presentationSize: CGSize {
        if idleSearch { return LauncherWindowController.searchSize }
        if isAtRoot && !isActionPanelOpen && !isPreviewOpen {
            let height = ListMetrics.contentHeight(of: sections, compact: false) + XCastMetrics.headerHeight + 1
            return CGSize(width: LauncherWindowController.size.width, height: min(LauncherWindowController.size.height, height))
        }
        if let editor = currentScreen.hostedEditor { return editor.preferredSize }
        switch currentScreen.moduleWorkspace?.id {
        case "focus": return CGSize(width: 510, height: 464)
        case "awake": return CGSize(width: 462, height: 384)
        case "media": return CGSize(width: 564, height: 316)
        case "windows": return CGSize(width: 540, height: 390)
        case "capture": return CGSize(width: 850, height: 588)
        case "monitor": return CGSize(width: 934, height: 638)
        default:
            if currentScreen.showsDetailPane || currentScreen.layout != .list { return CGSize(width: 804, height: 536) }
            return LauncherWindowController.size
        }
    }
}

struct ActivityMenu: View {
    @ObservedObject var viewModel: LauncherViewModel
    var body: some View {
        let activities = viewModel.livePills.filter { $0.moduleID != "media" }
        if let first = activities.first {
            Menu {
                ForEach(activities) { activity in
                    Button(activity.title) { activity.openAction() }
                    if let action = activity.quickAction, let title = activity.quickActionHelp {
                        Button(title) {
                            let message = action()
                            viewModel.refresh()
                            if let message { viewModel.showToast(message) }
                        }
                    }
                }
            } label: {
                Label(first.title, systemImage: first.symbol)
                    .monospacedDigit().font(.system(size: 12, weight: .medium))
                    .foregroundStyle(first.tint).lineLimit(1)
            }
            .menuStyle(.borderlessButton).fixedSize()
        }
    }
}
