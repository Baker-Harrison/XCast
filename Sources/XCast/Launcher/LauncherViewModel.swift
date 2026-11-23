import AppKit
import Carbon.HIToolbox
import Combine
import Darwin
import SwiftUI
import XCastCore
import XCastKit

@MainActor
final class SelectionState: ObservableObject {
    @Published var id: String?
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet {
            if query != oldValue { reload(resetSelection: true) }
        }
    }
    @Published var sections: [ResultSection] = []
    @Published var livePills: [ModuleLivePill] = []
    let selection = SelectionState()
    var selectedID: String? {
        get { selection.id }
        set { if selection.id != newValue { selection.id = newValue } }
    }
    @Published var isActionPanelOpen = false
    @Published var isPreviewOpen = false
    @Published var actionPanelIndex = 0
    @Published var stack: [LauncherScreen] = []
    @Published var toast: Toast?
    @Published var contentSize = LauncherWindowController.size

    weak var controller: LauncherWindowController?
    let environment: AppEnvironment

    var items: [ResultItem] = [] {
        didSet { itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    }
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
        stack = [root]
        attach(root)
        environment.appIndex.onChange = { [weak self] in
            guard let self, self.controller?.isVisible == true else { return }
            self.refresh()
        }
    }

    var currentScreen: LauncherScreen { stack[stack.count - 1] }
    var isAtRoot: Bool { stack.count == 1 }
    var isEditing: Bool { currentScreen.hostedEditor != nil }
    var isInWorkspace: Bool { currentScreen.moduleWorkspace != nil }
    var selectedItem: ResultItem? { selectedID.flatMap { itemsByID[$0] } ?? items.first }
    var selectedActions: [ItemAction] { selectedItem?.actions ?? [] }
    var previousApp: NSRunningApplication? { controller?.previousApp }

    var dockWorkspaces: [WorkspaceDockItem] {
        var list: [(id: String, title: String, symbol: String, color: Color)] = [
            ("clipboard", "Clipboard", "doc.on.clipboard.fill", .orange)
        ]
        let order: [(id: String, title: String, symbol: String, color: Color)] = [
            ("capture", "Captures", "camera.viewfinder", .pink),
            ("monitor", "Monitor", "gauge.with.dots.needle.67percent", XCastAccent.monitor),
            ("focus", "Focus", "timer", XCastAccent.focus),
            ("awake", "Awake", "bolt.fill", XCastAccent.awake),
            ("windows", "Windows", "rectangle.split.2x2.fill", XCastAccent.windows),
            ("media", "Media", "music.note", XCastAccent.media),
        ]
        for entry in order where environment.modules.module(withID: entry.id) != nil {
            list.append(entry)
        }
        return list.enumerated().map { index, item in
            WorkspaceDockItem(id: item.id, title: item.title, symbol: item.symbol, color: item.color, shortcutNumber: index + 1)
        }
    }

    func openWorkspace(_ id: String) {
        if currentScreen.moduleID == id && !isAtRoot { return }
        if !isAtRoot { popToRoot() }
        switch id {
        case "clipboard":
            push(ClipboardScreen(environment: environment))
        case "snippets":
            push(SnippetsScreen(environment: environment))
        case "files":
            push(FileSearchScreen(environment: environment))
        case "emoji":
            push(EmojiScreen())
        case "quicklinks":
            push(QuickLinksScreen(environment: environment))
        default:
            if let workspace = environment.modules.workspace(for: id) {
                push(WorkspaceScreen(workspace: workspace, moduleID: id))
            } else if let module = environment.modules.module(withID: id),
                      let firstList = module.commands().first(where: {
                          switch $0.action {
                          case .list, .grid, .liveList: return true
                          default: return false
                          }
                      }) {
                let item = ModuleItems.item(firstList, module: module)
                run(item)
            }
        }
    }

    func prepareForShow() {
        Signpost.measure("prepareForShow") { prepareForShowBody() }
    }

    private func prepareForShowBody() {
        popToRoot()
        syncContentSize()
        if !query.isEmpty { query = "" }
        environment.appIndex.reloadIfStale()
        environment.clipboard.poll()
        environment.modules.invalidateCommands()
        livePills = environment.modules.livePills()
        reload(resetSelection: true)
        startLiveUpdates()
    }

    func didHide() {
        closePreview()
        liveTimer?.invalidate()
        liveTimer = nil
        closeActionPanel()
        while stack.count > 1 {
            let top = stack.removeLast()
            top.didDisappear()
            top.onUpdate = nil
        }
        savedQueries.removeAll()
        savedSelections.removeAll()
        syncContentSize()
        setQuerySilently("")
        sections = []
        livePills = []
        items = []
        itemsByID = [:]
        selectedID = nil
        (stack.first as? RootScreen)?.releaseMemory()
        environment.modules.invalidateCommands()
        malloc_zone_pressure_relief(nil, 0)
    }

    func push(_ screen: LauncherScreen) {
        closeActionPanel()
        savedQueries.append(query)
        savedSelections.append(selectedID)
        stack.append(screen)
        attach(screen)
        screen.didAppear()
        setQuerySilently("")
        reload(resetSelection: true)
        selectInitialItem(of: screen)
        syncContentSize()
        controller?.focusContent()
    }

    func selectInitialItem(of screen: LauncherScreen) {
        if let id = screen.initialSelectionID, items.contains(where: { $0.id == id }) { selectedID = id }
    }

    func replaceTop(with screen: LauncherScreen) {
        guard !isAtRoot else { push(screen); return }
        currentScreen.didDisappear()
        stack[stack.count - 1] = screen
        attach(screen)
        screen.didAppear()
        setQuerySilently("")
        reload(resetSelection: true)
        syncContentSize()
        controller?.focusContent()
    }

    func pop() {
        closePreview()
        guard stack.count > 1 else { return }
        closeActionPanel()
        let top = stack.removeLast()
        top.didDisappear()
        top.onUpdate = nil
        setQuerySilently(savedQueries.popLast() ?? "")
        let restoredSelection = savedSelections.popLast() ?? nil
        livePills = environment.modules.livePills()
        reload(resetSelection: true)
        if let restoredSelection, items.contains(where: { $0.id == restoredSelection }) {
            selectedID = restoredSelection
        }
        syncContentSize()
        controller?.focusContent()
    }

    func syncContentSize() {
        let size = currentScreen.hostedEditor?.preferredSize ?? LauncherWindowController.size
        guard size != contentSize || controller?.panel.frame.size != size else { return }
        contentSize = size
        controller?.resize(to: size)
    }

    func exitEditor() {
        guard let editor = currentScreen.hostedEditor, editor.requestExit() else { return }
        leaveEditor()
    }

    func saveAndExitEditor() {
        guard let editor = currentScreen.hostedEditor else { return }
        editor.saveChanges()
        leaveEditor()
    }

    func discardAndExitEditor() {
        guard currentScreen.hostedEditor != nil else { return }
        leaveEditor()
    }

    func dismiss(_ editor: HostedEditor) {
        guard currentScreen.hostedEditor === editor else { return }
        leaveEditor()
    }

    func leaveEditor() {
        if currentScreen.closesLauncherOnExit { close() } else { pop() }
    }

    func popToRoot() {
        while stack.count > 1 { pop() }
    }

    func attach(_ screen: LauncherScreen) {
        screen.onUpdate = { [weak self, weak screen] in
            guard let self, let screen, screen === self.currentScreen else { return }
            self.reload(resetSelection: false)
        }
    }

    func setQuerySilently(_ value: String) {
        if query != value { query = value }
    }

    func startLiveUpdates() {
        liveTimer?.invalidate()
        liveTimer = MainThread.repeating(every: 1, tolerance: 0.25) { [weak self] in
            guard let self, !self.isActionPanelOpen else { return }
            if self.isAtRoot && self.query.isEmpty {
                self.livePills = self.environment.modules.livePills()
                return
            }
            let hasLiveCard = self.items.contains { item in
                if case .metric = item.style { return true }
                return item.id.hasPrefix("highlight:")
            }
            if hasLiveCard { self.refresh() }
        }
    }

    func refresh() {
        environment.modules.invalidateCommands()
        livePills = environment.modules.livePills()
        reload(resetSelection: false)
    }

    func reload(resetSelection: Bool) {
        var seen = Set<String>()
        var newSections: [ResultSection] = []
        for var section in currentScreen.sections(for: query) {
            section.items = section.items.filter { seen.insert($0.id).inserted }
            if !section.items.isEmpty { newSections.append(section) }
        }
        sections = newSections
        items = newSections.flatMap(\.items)
        if resetSelection || !items.contains(where: { $0.id == selectedID }) {
            selectedID = items.first?.id
        }
    }

    func run(_ item: ResultItem, actionIndex: Int = 0) {
        guard actionIndex < item.actions.count else { return }
        perform(item.actions[actionIndex], on: item)
    }

    func perform(_ action: ItemAction, on item: ResultItem) {
        closeActionPanel()
        closePreview()
        if isAtRoot { environment.usage.record(item.id, query: query) }
        action.handler(self)
    }

    func togglePreview() {
        if isPreviewOpen { closePreview() } else if selectedItem?.filePath != nil { isPreviewOpen = true }
    }

    func closePreview() {
        if isPreviewOpen { isPreviewOpen = false }
    }

    func toggleActionPanel() {
        closePreview()
        if isActionPanelOpen {
            closeActionPanel()
        } else if !selectedActions.isEmpty {
            actionPanelIndex = 0
            isActionPanelOpen = true
        }
    }

    func closeActionPanel() {
        if isActionPanelOpen { isActionPanelOpen = false }
    }

    func performActionPanelSelection() {
        guard let item = selectedItem, actionPanelIndex < item.actions.count else { return }
        perform(item.actions[actionPanelIndex], on: item)
    }
}
