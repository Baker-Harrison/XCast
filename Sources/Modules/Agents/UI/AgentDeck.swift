import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class AgentDeck: ObservableObject {
    public enum Mode: Equatable {
        case home
        case folders
        case thread(String)
    }

    @Published public private(set) var mode: Mode = .home
    @Published public var prompt = "" { didSet { if prompt != oldValue { resetSelection() } } }
    @Published public var folderQuery = "" { didSet { if folderQuery != oldValue { resetSelection() } } }
    @Published public private(set) var folder: String?
    @Published public var options: LaunchOptions
    @Published public var selection: Int?
    @Published public var showsDone = false { didSet { resetSelection() } }
    @Published public private(set) var focusRequest = 0
    @Published public var replyDrafts: [String: String] = [:]
    @Published public var isPickerOpen = false
    public let store: AgentStore
    private var editor: HostedEditor?
    private var storeObservation: AnyCancellable?
    private var storeVersion = 0
    private var cachedRows: (key: String, version: Int, rows: [DeckRow])?

    static let size = CGSize(width: 880, height: 620)

    public init(store: AgentStore) {
        self.store = store
        options = store.preferences.defaultOptions
        storeObservation = store.objectWillChange.sink { [weak self] _ in
            self?.storeVersion += 1
            self?.objectWillChange.send()
        }
        if let recent = store.folderSuggestions(for: "").first?.path { useFolder(recent) }
    }

    public var rows: [DeckRow] {
        let key = "\(mode)|\(prompt)|\(folderQuery)|\(showsDone)"
        if let cachedRows, cachedRows.key == key, cachedRows.version == storeVersion { return cachedRows.rows }
        let rows = buildRows()
        cachedRows = (key, storeVersion, rows)
        return rows
    }

    private func buildRows() -> [DeckRow] {
        switch mode {
        case .home:
            let matches = prompt.trimmingCharacters(in: .whitespaces).isEmpty ? [] : store.search(prompt)
            return DeckListing.homeRows(prompt: prompt, ordered: store.ordered(), matches: matches, showsDone: showsDone)
        case .folders:
            return DeckListing.folderRows(store.folderSuggestions(for: folderQuery))
        case .thread:
            return []
        }
    }

    public var selectedRow: DeckRow? {
        let rows = self.rows
        return selection.flatMap { rows.indices.contains($0) ? rows[$0] : nil }
    }

    public var currentThreadID: String? {
        if case .thread(let id) = mode { return id }
        return nil
    }

    public func present(thread id: String? = nil, prompt draft: String? = nil) {
        if let id, store.thread(id) != nil { open(id) } else { goHome() }
        if let draft { prompt = draft }
        if store.repositories.isEmpty { store.refreshRepositories() }
        store.refreshAvailability()
        guard editor == nil || editor?.isClosed == true else {
            requestFocus()
            return
        }
        let host = NSHostingView(rootView: AgentDeckView(deck: self))
        let hosted = HostedEditor(
            title: "Agents", preferredSize: Self.size, contentView: host,
            footerHints: [.init(keys: "↵", label: "Open"), .init(keys: "⌘↵", label: "New Thread"),
                          .init(keys: "⌘O", label: "Folder"), .init(keys: "⌘D", label: "Mark Done")],
            focus: { [weak self] in self?.requestFocus() },
            handleKey: { [weak self] event in self?.handleKey(event) ?? false },
            handleEscape: { [weak self] in self?.respondToEscape() ?? .exit },
            saveChanges: {},
            didClose: { [weak self] in
                self?.editor = nil
                self?.store.focusedThreadID = nil
            })
        editor = hosted
        XCastHost.presentEditor(hosted)
    }

    public func requestFocus() { focusRequest += 1 }

    public func goHome() {
        mode = .home
        store.focusedThreadID = nil
        resetSelection()
        requestFocus()
    }

    public func open(_ id: String) {
        mode = .thread(id)
        store.focusedThreadID = id
        store.markViewed(id)
        requestFocus()
    }

    public func showFolders() {
        folderQuery = ""
        mode = .folders
        resetSelection()
        requestFocus()
    }

    public func useFolder(_ path: String) {
        folder = path
        options = store.preferences.options(for: path)
    }

    public func startThread() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let folder else {
            showFolders()
            return
        }
        prompt = ""
        let thread = store.startThread(in: folder, prompt: text, options: options)
        open(thread.id)
    }

    public func activate(_ row: DeckRow?) {
        switch row {
        case .start: startThread()
        case .thread(let thread): open(thread.id)
        case .folder(let suggestion):
            useFolder(suggestion.path)
            mode = .home
            resetSelection()
            requestFocus()
        case .showDone: showsDone = true
        case .label, nil: break
        }
    }

    public func sendReply(to id: String) {
        let text = replyDrafts[id] ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        replyDrafts[id] = ""
        store.session(for: id)?.send(text)
    }

    func replyBinding(_ id: String) -> Binding<String> {
        Binding(get: { self.replyDrafts[id] ?? "" }, set: { self.replyDrafts[id] = $0 })
    }

    func optionsBinding(for id: String) -> Binding<LaunchOptions> {
        Binding(get: { self.store.thread(id)?.options ?? .standard }, set: { self.store.setOptions($0, for: id) })
    }

    private func resetSelection() {
        let rows = self.rows
        selection = DeckListing.defaultSelection(prompt: mode == .home ? prompt : "", rows: rows)
    }

    private func selectedThreadID() -> String? {
        if let id = currentThreadID { return id }
        if case .thread(let thread) = selectedRow { return thread.id }
        return nil
    }

    private func neighbour(_ offset: Int) -> String? {
        let threads = store.ordered().flatMap(\.1)
        guard let id = currentThreadID, let index = threads.firstIndex(where: { $0.id == id }) else { return threads.first?.id }
        let next = index + offset
        return threads.indices.contains(next) ? threads[next].id : nil
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = Int(event.keyCode)
        let character = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command, character == "d", let id = selectedThreadID() {
            store.setDone(id, !(store.thread(id)?.isDone ?? false))
            return true
        }
        if flags == .command, character == "p", let id = selectedThreadID() {
            store.togglePinned(id)
            return true
        }
        if flags == .command, character == "o", mode != .folders {
            showFolders()
            return true
        }
        switch mode {
        case .thread(let id):
            if flags == .command, character == "." { store.session(for: id)?.interrupt(); return true }
            if flags == [.command, .option], key == kVK_DownArrow || key == kVK_UpArrow {
                if let next = neighbour(key == kVK_DownArrow ? 1 : -1) { open(next) }
                return true
            }
            if flags == .command, character == "n" { goHome(); return true }
            return false
        case .home, .folders:
            if flags == .command, key == kVK_Delete, case .thread(let thread) = selectedRow {
                store.setArchived(thread.id, true)
                return true
            }
            switch key {
            case kVK_DownArrow where flags.isEmpty || flags == .control:
                selection = DeckListing.moved(selection, by: 1, in: rows); return true
            case kVK_UpArrow where flags.isEmpty || flags == .control:
                selection = DeckListing.moved(selection, by: -1, in: rows); return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if flags == .command, mode == .home { startThread(); return true }
                guard flags.isEmpty else { return false }
                activate(selectedRow)
                return true
            case kVK_Tab where mode == .folders && flags.isEmpty:
                if case .folder(let suggestion) = selectedRow {
                    folderQuery = store.completion(for: folderQuery, suggestion: suggestion)
                }
                return true
            default:
                return false
            }
        }
    }

    func respondToEscape() -> HostedEditor.EscapeResponse {
        if isPickerOpen {
            isPickerOpen = false
            return .consumed
        }
        switch mode {
        case .thread:
            goHome()
            return .consumed
        case .folders:
            mode = .home
            resetSelection()
            requestFocus()
            return .consumed
        case .home:
            if !prompt.isEmpty {
                prompt = ""
                return .consumed
            }
            if showsDone {
                showsDone = false
                return .consumed
            }
            return .exit
        }
    }
}
