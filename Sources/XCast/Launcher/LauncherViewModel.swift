import AppKit
import Carbon.HIToolbox
import Combine
import Darwin
import SwiftUI
import XCastCore
import XCastKit

struct WorkspaceDescriptor {
    let id: String
    let dockTitle: String
    let menuTitle: String
    let dockSymbol: String
    let menuSymbol: String
    let color: Color

    static let all: [WorkspaceDescriptor] = [
        WorkspaceDescriptor(id: "clipboard", dockTitle: "Clipboard", menuTitle: "Clipboard History", dockSymbol: "doc.on.clipboard.fill", menuSymbol: "doc.on.clipboard", color: .orange),
        WorkspaceDescriptor(id: "capture", dockTitle: "Captures", menuTitle: "Captures", dockSymbol: "camera.viewfinder", menuSymbol: "camera.viewfinder", color: .pink),
        WorkspaceDescriptor(id: "monitor", dockTitle: "Monitor", menuTitle: "System Monitor", dockSymbol: "gauge.with.dots.needle.67percent", menuSymbol: "gauge.with.dots.needle.67percent", color: XCastAccent.monitor),
        WorkspaceDescriptor(id: "focus", dockTitle: "Focus", menuTitle: "Focus Timer", dockSymbol: "timer", menuSymbol: "timer", color: XCastAccent.focus),
        WorkspaceDescriptor(id: "awake", dockTitle: "Awake", menuTitle: "Keep Awake", dockSymbol: "bolt.fill", menuSymbol: "bolt.fill", color: XCastAccent.awake),
        WorkspaceDescriptor(id: "windows", dockTitle: "Windows", menuTitle: "Window Snapping", dockSymbol: "rectangle.split.2x2.fill", menuSymbol: "rectangle.split.2x2.fill", color: XCastAccent.windows),
        WorkspaceDescriptor(id: "media", dockTitle: "Media", menuTitle: "Now Playing", dockSymbol: "music.note", menuSymbol: "music.note", color: XCastAccent.media),
    ]
}

@MainActor
final class SelectionState: ObservableObject {
    @Published var id: String?
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet {
            if !suppressQueryReload && query != oldValue {
                closeActionPanel()
                closePreview()
                Signpost.measure("launcherQueryResults") { reload(resetSelection: true) }
            }
        }
    }
    private var suppressQueryReload = false
    @Published var sections: [ResultSection] = []
    @Published var livePills: [ModuleLivePill] = []
    let selection = SelectionState()
    var selectedID: String? {
        get { selection.id }
        set { if selection.id != newValue { selection.id = newValue } }
    }
    @Published var isActionPanelOpen = false { didSet { if isAtRoot { syncContentSize() } } }
    @Published var isPreviewOpen = false { didSet { if isAtRoot { syncContentSize() } } }
    @Published var actionPanelIndex = 0
    @Published var stack: [LauncherScreen] = []
    @Published var toast: Toast?
    @Published var contentSize = LauncherWindowController.searchSize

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
        WorkspaceDescriptor.all
            .filter { $0.id == "clipboard" || environment.modules.module(withID: $0.id) != nil }
            .map { item in
                WorkspaceDockItem(id: item.id, title: item.dockTitle, symbol: item.dockSymbol,
                                  activity: livePills.first { $0.moduleID == item.id })
            }
    }

    func openWorkspace(_ id: String) {
        if id == "monitor", controller != nil, let workspace = environment.modules.workspace(for: id) {
            close()
            environment.modules.monitorInspector.present(workspace) { [weak self] in self?.openSettings(.module(id)) }
            return
        }
        if currentScreen.moduleID == id && !isAtRoot { return }
        if !isAtRoot && !(currentScreen is ToolDirectory) { popToRoot() }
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
        setQuerySilently("")
        syncContentSize()
        environment.appIndex.reloadIfStale()
        environment.modules.invalidateCommands()
        updateLivePills()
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
        setQuerySilently("")
        syncContentSize()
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
        let size = presentationSize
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
        guard stack.count > 1 else { return }
        closePreview()
        closeActionPanel()
        while stack.count > 1 {
            let top = stack.removeLast()
            top.didDisappear()
            top.onUpdate = nil
        }
        savedQueries.removeAll()
        savedSelections.removeAll()
        setQuerySilently("")
        updateLivePills()
        reload(resetSelection: true)
        syncContentSize()
        controller?.focusContent()
    }

    func attach(_ screen: LauncherScreen) {
        screen.onUpdate = { [weak self, weak screen] in
            guard let self, let screen, screen === self.currentScreen else { return }
            self.reload(resetSelection: false)
        }
    }

    func setQuerySilently(_ value: String) {
        guard query != value else { return }
        suppressQueryReload = true
        query = value
        suppressQueryReload = false
    }

    private func updateLivePills() {
        let next = environment.modules.livePills()
        if !Self.pillsEqual(livePills, next) { livePills = next }
    }

    private static func pillsEqual(_ lhs: [ModuleLivePill], _ rhs: [ModuleLivePill]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            if a.id != b.id || a.title != b.title || a.subtitle != b.subtitle || a.symbol != b.symbol
                || a.priority != b.priority || a.quickActionSymbol != b.quickActionSymbol {
                return false
            }
        }
        return true
    }

    func startLiveUpdates() {
        liveTimer?.invalidate()
        liveTimer = MainThread.repeating(every: 1, tolerance: 0.25) { [weak self] in
            guard let self, !self.isActionPanelOpen else { return }
            if self.isAtRoot && self.query.isEmpty {
                self.updateLivePills()
                return
            }
            if self.isAtRoot { self.refreshLiveResults() }
        }
    }

    func refresh() {
        environment.modules.invalidateCommands()
        updateLivePills()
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
        if isAtRoot { syncContentSize() }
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
