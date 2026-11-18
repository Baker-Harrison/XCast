import AppKit
import Combine
import SwiftUI

@MainActor
public final class AgentWorkspace: ObservableObject {
    public enum Selection: Equatable {
        case thread(String)
        case newThread
    }

    @Published public var selection: Selection = .newThread
    @Published public var sidebarQuery = ""
    @Published public var newThreadFolder: String?
    @Published public var newThreadOptions: LaunchOptions
    @Published public var drafts: [String: String] = [:]
    @Published public var composerFocus = 0
    @Published public var sidebarFocus = 0
    @Published public var isFolderPickerOpen = false
    @Published public var renamingThreadID: String?
    public let store: AgentStore
    private var storeObservation: AnyCancellable?

    static let newDraftKey = "new"

    public init(store: AgentStore) {
        self.store = store
        newThreadOptions = store.preferences.defaultOptions
        newThreadFolder = store.folderSuggestions(for: "").first?.path
        if let folder = newThreadFolder { newThreadOptions = store.preferences.options(for: folder) }
        storeObservation = store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    public var selectedThreadID: String? {
        if case .thread(let id) = selection { return id }
        return nil
    }

    public func select(_ id: String) {
        selection = .thread(id)
        store.focusedThreadID = id
        store.markViewed(id)
        composerFocus += 1
    }

    public func beginNewThread(folder: String? = nil, draft: String? = nil) {
        if let folder {
            newThreadFolder = folder
            newThreadOptions = store.preferences.options(for: folder)
        }
        if let draft { drafts[Self.newDraftKey] = draft }
        selection = .newThread
        store.focusedThreadID = nil
        composerFocus += 1
    }

    public func chooseFolder(_ path: String) {
        newThreadFolder = path
        newThreadOptions = store.preferences.options(for: path)
        isFolderPickerOpen = false
        composerFocus += 1
    }

    func draftBinding(_ key: String) -> Binding<String> {
        Binding(get: { self.drafts[key] ?? "" }, set: { self.drafts[key] = $0 })
    }

    func sendNewThread() {
        let prompt = (drafts[Self.newDraftKey] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        guard let folder = newThreadFolder else {
            isFolderPickerOpen = true
            return
        }
        drafts[Self.newDraftKey] = ""
        let thread = store.startThread(in: folder, prompt: prompt, options: newThreadOptions)
        select(thread.id)
    }

    func send(to id: String) {
        let text = drafts[id] ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        drafts[id] = ""
        store.session(for: id)?.send(text)
    }

    func optionsBinding(for id: String) -> Binding<LaunchOptions> {
        Binding(get: { self.store.thread(id)?.options ?? .standard },
                set: { self.store.setOptions($0, for: id) })
    }

    func revealFolder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func selectAdjacent(_ offset: Int) {
        let visible = store.search(sidebarQuery)
        guard !visible.isEmpty else { return }
        let current = selectedThreadID.flatMap { id in visible.firstIndex { $0.id == id } } ?? (offset > 0 ? -1 : visible.count)
        let next = min(max(current + offset, 0), visible.count - 1)
        select(visible[next].id)
    }
}

final class AgentWindow: NSWindow {
    var keyHandler: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyHandler?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
public final class AgentWindowController: NSObject, NSWindowDelegate {
    public let workspace: AgentWorkspace
    private var window: AgentWindow?

    public init(store: AgentStore) {
        workspace = AgentWorkspace(store: store)
        super.init()
    }

    public var isVisible: Bool { window?.isVisible == true }

    public func show() {
        NSApp.activate()
        let window = self.window ?? makeWindow()
        window.makeKeyAndOrderFront(nil)
        if let id = workspace.selectedThreadID { workspace.store.focusedThreadID = id; workspace.store.markViewed(id) }
        workspace.composerFocus += 1
    }

    public func showThread(_ id: String) {
        workspace.select(id)
        show()
    }

    public func showNewThread(folder: String? = nil, draft: String? = nil) {
        workspace.beginNewThread(folder: folder, draft: draft)
        show()
    }

    public func close() {
        window?.orderOut(nil)
        workspace.store.focusedThreadID = nil
    }

    private func makeWindow() -> AgentWindow {
        let host = NSHostingController(rootView: AgentWorkspaceView(workspace: workspace))
        let window = AgentWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        window.contentViewController = host
        window.title = "Agents"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 820, height: 520)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("XCastAgentsWindow")
        if !window.setFrameUsingName("XCastAgentsWindow") {
            window.setContentSize(NSSize(width: 1180, height: 780))
            window.center()
        }
        window.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        self.window = window
        return window
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let store = workspace.store
        switch (flags, key) {
        case ([.command], "n"): workspace.beginNewThread(); return true
        case ([.command], "f"), ([.command], "k"): workspace.sidebarFocus += 1; return true
        case ([.command], "l"): workspace.composerFocus += 1; return true
        case ([.command], "."):
            if let id = workspace.selectedThreadID { store.session(for: id)?.interrupt() }
            return true
        case ([.command, .shift], "d"):
            if let id = workspace.selectedThreadID { store.setDone(id, !(store.thread(id)?.isDone ?? false)) }
            return true
        case ([.command, .shift], "p"):
            if let id = workspace.selectedThreadID { store.togglePinned(id) }
            return true
        case ([.command, .option], "\u{F701}"): workspace.selectAdjacent(1); return true
        case ([.command, .option], "\u{F700}"): workspace.selectAdjacent(-1); return true
        case ([.command], "o"):
            if workspace.selection == .newThread { workspace.isFolderPickerOpen = true; return true }
            return false
        default: return false
        }
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        guard let id = workspace.selectedThreadID else { return }
        workspace.store.focusedThreadID = id
        workspace.store.markViewed(id)
    }

    public func windowDidResignKey(_ notification: Notification) {
        workspace.store.focusedThreadID = nil
    }
}
