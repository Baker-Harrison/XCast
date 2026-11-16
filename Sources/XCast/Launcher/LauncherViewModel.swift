import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastCore
import XCastKit

@MainActor
final class SelectionState: ObservableObject {
    @Published var id: String?
}

/// State and behaviour of the launcher UI: the screen stack, the query,
/// the selection, the action panel and keyboard handling.
@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet {
            if query != oldValue { reload(resetSelection: true) }
        }
    }
    @Published private(set) var sections: [ResultSection] = []
    let selection = SelectionState()
    var selectedID: String? {
        get { selection.id }
        set { if selection.id != newValue { selection.id = newValue } }
    }
    @Published private(set) var isActionPanelOpen = false
    /// Quick Look: a large preview of the selected item's file over the results.
    @Published private(set) var isPreviewOpen = false
    @Published var actionPanelIndex = 0
    @Published private(set) var stack: [LauncherScreen] = []
    @Published private(set) var toast: Toast?
    @Published private(set) var contentSize = LauncherWindowController.size

    weak var controller: LauncherWindowController?
    let environment: AppEnvironment

    private var items: [ResultItem] = [] {
        didSet { itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    }
    private var itemsByID: [String: ResultItem] = [:]
    private var savedQueries: [String] = []
    private var savedSelections: [String?] = []
    private var toastWorkItem: DispatchWorkItem?
    /// Ticks while the launcher is open, so live cards (timers, stats) stay current.
    private var liveTimer: Timer?

    init(environment: AppEnvironment) {
        self.environment = environment
        let root = RootScreen(environment: environment)
        stack = [root]
        attach(root)
        environment.appIndex.onChange = { [weak self] in self?.refresh() }
        reload(resetSelection: true)
    }

    // MARK: - Derived state

    var currentScreen: LauncherScreen { stack[stack.count - 1] }
    var isAtRoot: Bool { stack.count == 1 }
    var isEditing: Bool { currentScreen.hostedEditor != nil }
    var selectedItem: ResultItem? { selectedID.flatMap { itemsByID[$0] } ?? items.first }
    var selectedActions: [ItemAction] { selectedItem?.actions ?? [] }
    var previousApp: NSRunningApplication? { controller?.previousApp }

    // MARK: - Lifecycle

    func prepareForShow() {
        popToRoot()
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
        popToRoot()
        if !query.isEmpty { query = "" }
    }

    // MARK: - Navigation

    func push(_ screen: LauncherScreen) {
        closeActionPanel()
        savedQueries.append(query)
        savedSelections.append(selectedID)
        stack.append(screen)
        attach(screen)
        screen.didAppear()
        setQuerySilently("")
        reload(resetSelection: true)
        syncContentSize()
        controller?.focusContent()
    }

    /// Replaces the top screen (used when one screen leads to another, e.g. running a script).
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

    private func syncContentSize() {
        let size = currentScreen.hostedEditor?.preferredSize ?? LauncherWindowController.size
        guard size != contentSize else { return }
        contentSize = size
        controller?.resize(to: size)
    }

    func exitEditor() {
        guard let editor = currentScreen.hostedEditor, !editor.handleEscape() else { return }
        if currentScreen.closesLauncherOnExit { close() } else { pop() }
    }

    func dismiss(_ editor: HostedEditor) {
        guard currentScreen.hostedEditor === editor else { return }
        if currentScreen.closesLauncherOnExit { close() } else { pop() }
    }

    func popToRoot() {
        while stack.count > 1 { pop() }
    }

    private func attach(_ screen: LauncherScreen) {
        screen.onUpdate = { [weak self, weak screen] in
            guard let self, let screen, screen === self.currentScreen else { return }
            self.reload(resetSelection: false)
        }
    }

    private func setQuerySilently(_ value: String) {
        // didSet reloads; callers reload explicitly afterwards anyway.
        if query != value { query = value }
    }

    // MARK: - Results

    private func startLiveUpdates() {
        liveTimer?.invalidate()
        liveTimer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in
            guard let self, !self.isActionPanelOpen else { return }
            let hasLiveCard = self.items.contains { item in
                if case .metric = item.style { return true }
                return false
            }
            if hasLiveCard { self.refresh() }
        }
    }

    /// Rebuilds everything, including module commands. Typing reuses them instead.
    func refresh() {
        environment.modules.invalidateCommands()
        reload(resetSelection: false)
    }

    private func reload(resetSelection: Bool) {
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

    func select(_ item: ResultItem) {
        selectedID = item.id
    }

    // MARK: - Mouse

    /// Set when the mouse picked the selection, so the list doesn't scroll the row out from
    /// under the pointer (keyboard moves still scroll to keep the selection visible).
    private(set) var selectionByMouse = false
    private var lastHoverLocation: NSPoint?
    private var lastClick: (id: String, time: TimeInterval)?

    /// Hovering highlights a row, but only when the mouse really moved: rows sliding under a
    /// still pointer (typing, arrow keys, scrolling) never steal the selection.
    func hover(_ item: ResultItem) {
        let location = NSEvent.mouseLocation
        defer { lastHoverLocation = location }
        guard let last = lastHoverLocation, last != location, !isActionPanelOpen, selectedID != item.id else { return }
        selectionByMouse = true
        selectedID = item.id
    }

    /// One click opens a row. In lists with a detail pane (clipboard, snippets, captures) one
    /// click selects to preview and a double-click opens. Both respond immediately.
    func click(_ item: ResultItem) {
        if isActionPanelOpen { closeActionPanel(); return }
        if selectedID != item.id {
            selectionByMouse = true
            selectedID = item.id
        }
        let now = ProcessInfo.processInfo.systemUptime
        if currentScreen.showsDetailPane || currentScreen.layout != .list {
            if let last = lastClick, last.id == item.id, now - last.time <= NSEvent.doubleClickInterval {
                lastClick = nil
                run(item)
            } else {
                lastClick = (item.id, now)
            }
        } else {
            run(item)
        }
        controller?.focusSearchField()
    }

    /// Highlights the action under the pointer in the ⌘K panel (only when the mouse moved).
    func hoverAction(_ index: Int) {
        let location = NSEvent.mouseLocation
        defer { lastHoverLocation = location }
        guard let last = lastHoverLocation, last != location else { return }
        actionPanelIndex = index
    }

    /// Reads and clears the "selected with the mouse" flag.
    func consumeMouseSelection() -> Bool {
        defer { selectionByMouse = false }
        return selectionByMouse
    }

    private func moveSelection(_ delta: Int) {
        selectionByMouse = false
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    /// Up/down in a grid: same column one row away, crossing into the next or previous group.
    private func moveGridRow(_ delta: Int, columns: Int) {
        selectionByMouse = false
        guard !sections.isEmpty else { return }
        let s = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        let i = sections[s].items.firstIndex { $0.id == selectedID } ?? 0
        let column = i % columns
        let target = i + delta * columns
        if sections[s].items.indices.contains(target) {
            selectedID = sections[s].items[target].id
        } else if delta > 0, i / columns < (sections[s].items.count - 1) / columns {
            selectedID = sections[s].items.last?.id // a shorter last row below
        } else if delta > 0, s + 1 < sections.count {
            let next = sections[s + 1].items
            selectedID = next[min(column, next.count - 1)].id
        } else if delta < 0, s > 0 {
            let prev = sections[s - 1].items
            let lastRowStart = (prev.count - 1) / columns * columns
            selectedID = prev[min(lastRowStart + column, prev.count - 1)].id
        }
    }

    private func moveSelectionToSection(_ delta: Int) {
        selectionByMouse = false
        guard !sections.isEmpty else { return }
        let current = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        let next = min(max(current + delta, 0), sections.count - 1)
        selectedID = sections[next].items.first?.id
    }

    // MARK: - Running actions

    func run(_ item: ResultItem, actionIndex: Int = 0) {
        guard actionIndex < item.actions.count else { return }
        perform(item.actions[actionIndex], on: item)
    }

    func perform(_ action: ItemAction, on item: ResultItem) {
        closeActionPanel()
        closePreview()
        if isAtRoot { environment.frecency.record(item.id) }
        action.handler(self)
    }

    // MARK: - Action panel (⌘K)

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

    // MARK: - Context API used by actions

    func close() {
        controller?.hide()
    }

    /// Closes the launcher and shows a HUD.
    func closeWithHUD(_ message: String, symbol: String = "checkmark.circle.fill") {
        close()
        HUD.show(message, symbol: symbol)
    }

    func showToast(_ message: String, style: Toast.Style = .success) {
        toastWorkItem?.cancel()
        toast = Toast(message: message, style: style)
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func copy(_ text: String, message: String = "Copied to Clipboard") {
        PasteService.copy(text)
        closeWithHUD(message)
    }

    func paste(_ text: String, cursorOffsetFromEnd: Int? = nil) {
        let target = previousApp
        close()
        if !PasteService.paste(text, into: target, cursorOffsetFromEnd: cursorOffsetFromEnd) {
            HUD.show("Copied – grant Accessibility access to paste", symbol: "exclamationmark.triangle.fill")
        }
    }

    func open(_ url: URL) {
        close()
        NSWorkspace.shared.open(url)
    }

    func openSettings(_ tab: SettingsTab? = nil) {
        close()
        environment.openSettings(tab)
    }

    // MARK: - Keyboard

    /// Returns `true` if the event was handled and should not reach the text field.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyShortcut.relevantModifiers)
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if let editor = currentScreen.hostedEditor {
            if keyCode == kVK_Escape { exitEditor(); return true }
            if keyCode == kVK_ANSI_W && flags == .command { exitEditor(); return true }
            return editor.handleKey(event)
        }

        // Quick Look: Space (with nothing typed) or ⌘Y, like Finder.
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
        // ⌘C copies selected search text first; only then the selected item.
        if keyCode == kVK_ANSI_C && flags == .command && (controller?.searchFieldHasSelection ?? false) {
            return false
        }
        // ⌘⌫ edits typed text; it only acts on the selected item when the search field is empty.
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

        // Emacs-style navigation.
        if flags == .control {
            if chars == "n" || chars == "j" { moveSelection(1); return true }
            if chars == "p" { moveSelection(-1); return true }
        }

        // Action shortcuts (⌘⇧C, ⌃X, ...).
        if !flags.isEmpty, let item = selectedItem,
           let action = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
            perform(action, on: item)
            return true
        }
        return false
    }
}
