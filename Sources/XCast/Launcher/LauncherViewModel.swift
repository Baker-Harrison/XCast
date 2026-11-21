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
    var selectedItem: ResultItem? { selectedID.flatMap { itemsByID[$0] } ?? items.first }
    var selectedActions: [ItemAction] { selectedItem?.actions ?? [] }
    var previousApp: NSRunningApplication? { controller?.previousApp }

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
        liveTimer = MainThread.repeating(every: 2, tolerance: 0.4) { [weak self] in
            guard let self, !self.isActionPanelOpen else { return }
            let hasLiveCard = self.items.contains { item in
                if case .metric = item.style { return true }
                return item.id.hasPrefix("highlight:")
            }
            if hasLiveCard { self.refresh() }
        }
    }

    func refresh() {
        environment.modules.invalidateCommands()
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

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyShortcut.relevantModifiers)
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if let editor = currentScreen.hostedEditor {
            if keyCode == kVK_Escape { exitEditor(); return true }
            if keyCode == kVK_ANSI_W && flags == .command { exitEditor(); return true }
            if editor.isConfirmingDiscard {
                if (keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter) && flags.isEmpty {
                    saveAndExitEditor()
                    return true
                }
                if keyCode == kVK_Delete && flags == .command {
                    discardAndExitEditor()
                    return true
                }
                editor.keepEditing()
            }
            return editor.handleKey(event)
        }

        if !isActionPanelOpen, selectedItem?.filePath != nil || isPreviewOpen {
            if (keyCode == kVK_Space && flags.isEmpty && query.isEmpty) || (keyCode == kVK_ANSI_Y && flags == .command) {
                togglePreview()
                return true
            }
            if isPreviewOpen && keyCode == kVK_Escape {
                closePreview()
                return true
            }
        }
        if keyCode == kVK_ANSI_C && flags == .command && (controller?.searchFieldHasSelection ?? false) {
            return false
        }
        if keyCode == kVK_Delete && flags == .command && !query.isEmpty {
            return false
        }

        if isActionPanelOpen {
            switch keyCode {
            case kVK_DownArrow:
                actionPanelIndex = min(actionPanelIndex + 1, max(0, selectedActions.count - 1)); return true
            case kVK_UpArrow:
                actionPanelIndex = max(actionPanelIndex - 1, 0); return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                performActionPanelSelection(); return true
            case kVK_Escape:
                closeActionPanel(); return true
            case kVK_ANSI_K where flags == .command:
                closeActionPanel(); return true
            default:
                break
            }
        }

        if case .grid(let columns) = currentScreen.layout, flags.intersection([.command, .control, .option]).isEmpty {
            switch keyCode {
            case kVK_LeftArrow: moveSelection(-1); return true
            case kVK_RightArrow: moveSelection(1); return true
            case kVK_DownArrow: moveGridRow(1, columns: columns); return true
            case kVK_UpArrow: moveGridRow(-1, columns: columns); return true
            default: break
            }
        }

        switch keyCode {
        case kVK_DownArrow:
            if flags.contains(.option) { moveSelectionToSection(1) } else { moveSelection(1) }
            return true
        case kVK_UpArrow:
            if flags.contains(.option) { moveSelectionToSection(-1) } else { moveSelection(-1) }
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = selectedItem else { return true }
            if flags.isEmpty {
                run(item, actionIndex: 0)
            } else if flags == .command {
                run(item, actionIndex: 1)
            } else if let action = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
                perform(action, on: item)
            }
            return true
        case kVK_Escape:
            if !query.isEmpty && isAtRoot {
                query = ""
            } else if !isAtRoot {
                pop()
            } else {
                close()
            }
            return true
        case kVK_ANSI_K where flags == .command:
            toggleActionPanel()
            return true
        case kVK_ANSI_Comma where flags == .command:
            openSettings()
            return true
        case kVK_ANSI_W where flags == .command:
            close()
            return true
        case kVK_Delete where flags.isEmpty && query.isEmpty && !isAtRoot:
            pop()
            return true
        case kVK_ANSI_LeftBracket where flags == .command:
            pop()
            return true
        default:
            break
        }

        if flags == .control {
            if chars == "n" || chars == "j" { moveSelection(1); return true }
            if chars == "p" { moveSelection(-1); return true }
        }

        if !flags.isEmpty, let item = selectedItem,
        let action = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
            perform(action, on: item)
            return true
        }
        return false
    }
}
