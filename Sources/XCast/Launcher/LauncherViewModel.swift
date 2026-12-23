import AppKit
import Carbon.HIToolbox
import Combine
import Darwin
import SwiftUI
import XCastCore
import XCastKit

struct WorkspaceDescriptor {
    let id, dockTitle, menuTitle, dockSymbol, menuSymbol: String
    let color: Color

    static let all: [WorkspaceDescriptor] = [
        .init(id: "clipboard", dockTitle: "Clipboard", menuTitle: "Clipboard History", dockSymbol: "doc.on.clipboard.fill", menuSymbol: "doc.on.clipboard", color: .orange),
        .init(id: "capture", dockTitle: "Captures", menuTitle: "Captures", dockSymbol: "camera.viewfinder", menuSymbol: "camera.viewfinder", color: .pink),
        .init(id: "monitor", dockTitle: "Monitor", menuTitle: "System Monitor", dockSymbol: "gauge.with.dots.needle.67percent", menuSymbol: "gauge.with.dots.needle.67percent", color: XCastAccent.monitor),
        .init(id: "focus", dockTitle: "Focus", menuTitle: "Focus Timer", dockSymbol: "timer", menuSymbol: "timer", color: XCastAccent.focus),
        .init(id: "awake", dockTitle: "Awake", menuTitle: "Keep Awake", dockSymbol: "bolt.fill", menuSymbol: "bolt.fill", color: XCastAccent.awake),
        .init(id: "windows", dockTitle: "Windows", menuTitle: "Window Snapping", dockSymbol: "rectangle.split.2x2.fill", menuSymbol: "rectangle.split.2x2.fill", color: XCastAccent.windows),
        .init(id: "media", dockTitle: "Media", menuTitle: "Now Playing", dockSymbol: "music.note", menuSymbol: "music.note", color: XCastAccent.media),
    ]
}

@MainActor
final class SelectionState: ObservableObject { @Published var id: String? }

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query = "" {
        didSet {
            if !suppressQueryReload && query != oldValue {
                closeActionPanel(); closePreview()
                Signpost.measure("launcherQueryResults") { reload(resetSelection: true) }
            }
        }
    }
    private var suppressQueryReload = false
    @Published var sections: [ResultSection] = []
    let selection = SelectionState()
    var selectedID: String? { get { selection.id } set { if selection.id != newValue { selection.id = newValue } } }
    @Published var isActionPanelOpen = false { didSet { if isAtRoot { syncContentSize() } } }
    @Published var isPreviewOpen = false { didSet { if isAtRoot { syncContentSize() } } }
    @Published var actionPanelIndex = 0
    @Published var stack: [LauncherScreen] = []
    @Published var toast: Toast?
    @Published var contentSize = LauncherWindowController.searchSize

    weak var controller: LauncherWindowController?
    let environment: AppEnvironment
    var items: [ResultItem] = [] { didSet { itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) } }
    var itemsByID: [String: ResultItem] = [:]
    var savedQueries: [String] = []
    var savedSelections: [String?] = []
    var toastTask: Task<Void, Never>?
    var selectionByMouse = false
    var lastHoverLocation: NSPoint?
    var lastClick: (id: String, time: TimeInterval)?
    var liveTimer: Timer?

    init(environment: AppEnvironment) {
        self.environment = environment
        let root = RootScreen(environment: environment)
        stack = [root]; attach(root)
        environment.appIndex.onChange = { [weak self] in if self?.controller?.isVisible == true { self?.refresh() } }
    }

    var currentScreen: LauncherScreen { stack[stack.count - 1] }
    var isAtRoot: Bool { stack.count == 1 }
    var isEditing: Bool { currentScreen.hostedEditor != nil }
    var isInWorkspace: Bool { currentScreen.moduleWorkspace != nil }
    var selectedItem: ResultItem? { selectedID.flatMap { itemsByID[$0] } ?? items.first }
    var selectedActions: [ItemAction] { selectedItem?.actions ?? [] }
    var previousApp: NSRunningApplication? { controller?.previousApp }

    var dockWorkspaces: [WorkspaceDescriptor] {
        WorkspaceDescriptor.all
            .filter { $0.id == "clipboard" || environment.modules.module(withID: $0.id) != nil }
    }

    func openAllTools() {
        guard !(currentScreen is ToolDirectory) else { return }
        popToRoot()
        push(ToolDirectory(environment: environment))
    }

    func openWorkspace(_ id: String) {
        if id == "monitor", controller != nil, let ws = environment.modules.workspace(for: id) {
            close(); environment.modules.monitorInspector.present(ws) { [weak self] in self?.openSettings(.module(id)) }; return
        }
        if currentScreen.moduleID == id && !isAtRoot { return }
        if !isAtRoot && !(currentScreen is ToolDirectory) { popToRoot() }
        switch id {
        case "clipboard": push(ClipboardScreen(environment: environment))
        case "snippets": push(SnippetsScreen(environment: environment))
        case "files": push(FileSearchScreen(environment: environment))
        case "emoji": push(EmojiScreen())
        case "quicklinks": push(QuickLinksScreen(environment: environment))
        default:
            if let ws = environment.modules.workspace(for: id) {
                push(WorkspaceScreen(workspace: ws, moduleID: id))
            } else if let m = environment.modules.module(withID: id),
                      let list = m.commands().first(where: { switch $0.action { case .list, .grid, .liveList: true; default: false } }) {
                run(ModuleItems.item(list, module: m))
            }
        }
    }

    func prepareForShow() {
        Signpost.measure("prepareForShow") {
            popToRoot(); setQuerySilently(""); syncContentSize()
            environment.appIndex.reloadIfStale(); environment.modules.invalidateCommands()
            reload(resetSelection: true); startLiveUpdates()
        }
    }

    func didHide() {
        closePreview(); liveTimer?.invalidate(); liveTimer = nil
        resetNavigation(); syncContentSize()
        sections = []; items = []; itemsByID = [:]; selectedID = nil
        (stack.first as? RootScreen)?.releaseMemory(); environment.modules.invalidateCommands()
        malloc_zone_pressure_relief(nil, 0)
    }

    func push(_ screen: LauncherScreen) {
        closeActionPanel(); savedQueries.append(query); savedSelections.append(selectedID)
        stack.append(screen); attach(screen); screen.didAppear(); setQuerySilently("")
        reload(resetSelection: true)
        if let id = screen.initialSelectionID, items.contains(where: { $0.id == id }) { selectedID = id }
        syncContentSize(); controller?.focusContent()
    }

    func replaceTop(with screen: LauncherScreen) {
        guard !isAtRoot else { push(screen); return }
        currentScreen.didDisappear(); stack[stack.count - 1] = screen
        attach(screen); screen.didAppear(); setQuerySilently("")
        reload(resetSelection: true); syncContentSize(); controller?.focusContent()
    }

    private func removeTopScreen() { let top = stack.removeLast(); top.didDisappear(); top.onUpdate = nil }

    func pop() {
        closePreview(); guard stack.count > 1 else { return }
        closeActionPanel(); removeTopScreen()
        setQuerySilently(savedQueries.popLast() ?? "")
        let restored = savedSelections.popLast() ?? nil
        reload(resetSelection: true)
        if let restored, items.contains(where: { $0.id == restored }) { selectedID = restored }
        syncContentSize(); controller?.focusContent()
    }

    func syncContentSize() {
        let size = presentationSize
        guard size != contentSize || controller?.panel.frame.size != size else { return }
        contentSize = size; controller?.resize(to: size)
    }

    func exitEditor() { if currentScreen.hostedEditor?.requestExit() == true { leaveEditor() } }
    func saveAndExitEditor() { if let e = currentScreen.hostedEditor { e.saveChanges(); leaveEditor() } }
    func discardAndExitEditor() { if currentScreen.hostedEditor != nil { leaveEditor() } }
    func dismiss(_ editor: HostedEditor) { if currentScreen.hostedEditor === editor { leaveEditor() } }
    func leaveEditor() { currentScreen.closesLauncherOnExit ? close() : pop() }

    private func resetNavigation() {
        closeActionPanel(); while stack.count > 1 { removeTopScreen() }
        savedQueries.removeAll(); savedSelections.removeAll(); setQuerySilently("")
    }

    func popToRoot() {
        guard stack.count > 1 else { return }
        closePreview(); resetNavigation(); reload(resetSelection: true); syncContentSize(); controller?.focusContent()
    }

    func attach(_ screen: LauncherScreen) {
        screen.onUpdate = { [weak self, weak screen] in
            if let self, let screen, screen === self.currentScreen { self.reload(resetSelection: false) }
        }
    }

    func setQuerySilently(_ value: String) {
        guard query != value else { return }
        suppressQueryReload = true; query = value; suppressQueryReload = false
    }

    func startLiveUpdates() {
        liveTimer?.invalidate()
        liveTimer = MainThread.repeating(every: 1, tolerance: 0.25) { [weak self] in
            guard let self, !self.isActionPanelOpen, self.isAtRoot else { return }
            if !self.query.isEmpty { self.refreshLiveResults() }
        }
    }

    func refresh() { environment.modules.invalidateCommands(); reload(resetSelection: false) }

    func reload(resetSelection: Bool) {
        var seen = Set<String>()
        sections = currentScreen.sections(for: query).compactMap { section in
            var s = section; s.items = s.items.filter { seen.insert($0.id).inserted }
            return s.items.isEmpty ? nil : s
        }
        if isAtRoot { syncContentSize() }
        items = sections.flatMap(\.items)
        if resetSelection || !items.contains(where: { $0.id == selectedID }) { selectedID = items.first?.id }
    }

    func run(_ item: ResultItem, actionIndex: Int = 0) { if actionIndex < item.actions.count { perform(item.actions[actionIndex], on: item) } }
    func perform(_ action: ItemAction, on item: ResultItem) {
        closeActionPanel(); closePreview()
        if isAtRoot { environment.usage.record(item.id, query: query) }
        action.handler(self)
    }

    func togglePreview() { if isPreviewOpen { closePreview() } else if selectedItem?.filePath != nil { isPreviewOpen = true } }
    func closePreview() { if isPreviewOpen { isPreviewOpen = false } }
    func closeActionPanel() { if isActionPanelOpen { isActionPanelOpen = false } }
    func toggleActionPanel() {
        closePreview()
        if isActionPanelOpen { closeActionPanel() } else if !selectedActions.isEmpty { actionPanelIndex = 0; isActionPanelOpen = true }
    }
    func performActionPanelSelection() {
        if let item = selectedItem, actionPanelIndex < item.actions.count { perform(item.actions[actionPanelIndex], on: item) }
    }
}
