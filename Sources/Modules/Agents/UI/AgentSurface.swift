import AppKit
import Combine
import SwiftUI
import XCastKit

public struct ComposerDraft: Equatable {
    public var text = ""
    public var attachments: [AgentAttachment] = []

    public var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty }
}

public enum ComposerSuggestion: Equatable, Identifiable {
    case command(SlashCommand)
    case file(String)

    public var id: String {
        switch self {
        case .command(let command): "command:\(command.name)"
        case .file(let path): "file:\(path)"
        }
    }
}

@MainActor
public final class AgentSurface: ObservableObject {
    @Published public private(set) var threadID: String?
    @Published public private(set) var newFolder: String?
    @Published public var newOptions: LaunchOptions
    @Published public var drafts: [String: ComposerDraft] = [:]
    @Published public private(set) var focusRequest = 0
    @Published public var isModelMenuOpen = false
    @Published public var isFolderMenuOpen = false
    @Published public private(set) var suggestions: [ComposerSuggestion] = []
    @Published public var suggestionIndex = 0
    @Published public private(set) var cursorRequest: (token: Int, location: Int)?
    @Published public var isDropTargeted = false
    public let store: AgentStore
    var trigger: ComposerTrigger?
    private var editor: HostedEditor?
    private var storeObservation: AnyCancellable?

    static let size = CGSize(width: 820, height: 600)
    static let newKey = "new"

    private let host: XCastHosting

    public init(store: AgentStore, host: XCastHosting) {
        self.host = host
        self.store = store
        newOptions = store.preferences.defaultOptions
        storeObservation = store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        if let recent = store.folderSuggestions(for: "").first?.path { chooseFolder(recent) }
    }

    var draftKey: String { threadID ?? Self.newKey }
    var folder: String? { threadID.flatMap { store.thread($0)?.folder } ?? newFolder }
    var thread: AgentThread? { threadID.flatMap { store.thread($0) } }

    var draft: ComposerDraft {
        get { drafts[draftKey] ?? ComposerDraft() }
        set { drafts[draftKey] = newValue }
    }

    var options: LaunchOptions {
        get { thread?.options ?? newOptions }
        set {
            if let threadID { store.setOptions(newValue, for: threadID) } else { newOptions = newValue }
        }
    }

    public func present(thread id: String? = nil, prompt: String? = nil) {
        if let id, store.thread(id) != nil { open(id) } else { startNew() }
        if let prompt { draft.text = prompt; cursorRequest = (focusRequest, (prompt as NSString).length) }
        if let folder { store.refreshCommands(for: folder) }
        store.refreshAvailability()
        if store.repositories.isEmpty { store.refreshRepositories() }
        guard editor == nil || editor?.isClosed == true else {
            requestFocus()
            return
        }
        let hosted = HostedEditor(
            title: "Agents", preferredSize: Self.size, contentView: NSHostingView(rootView: ConversationView(surface: self)),
            footerHints: [.init(keys: "↵", label: "Send"), .init(keys: "/", label: "Commands"),
                          .init(keys: "@", label: "Files"), .init(keys: "⌘D", label: "Mark Done")],
            focus: { [weak self] in self?.requestFocus() },
            handleKey: { [weak self] event in self?.handleKey(event) ?? false },
            handleEscape: { [weak self] in self?.respondToEscape() ?? .exit },
            saveChanges: {},
            didClose: { [weak self] in
                self?.editor = nil
                self?.store.focusedThreadID = nil
            })
        editor = hosted
        host.presentEditor(hosted)
    }

    public func requestFocus() { focusRequest += 1 }

    public func open(_ id: String) {
        threadID = id
        store.focusedThreadID = id
        store.markViewed(id)
        clearSuggestions()
        requestFocus()
    }

    public func startNew(in folder: String? = nil) {
        threadID = nil
        store.focusedThreadID = nil
        if let folder { chooseFolder(folder) }
        clearSuggestions()
        requestFocus()
    }

    public func chooseFolder(_ path: String) {
        newFolder = path
        newOptions = store.preferences.options(for: path)
        isFolderMenuOpen = false
        store.refreshCommands(for: path)
        requestFocus()
    }

    public func send() {
        let current = draft
        guard !current.isEmpty else { return }
        if let threadID {
            draft = ComposerDraft()
            store.session(for: threadID)?.send(current.text, attachments: current.attachments)
            return
        }
        guard let folder = newFolder else {
            isFolderMenuOpen = true
            return
        }
        draft = ComposerDraft()
        let thread = store.startThread(in: folder, prompt: current.text, attachments: current.attachments, options: newOptions)
        open(thread.id)
    }

    public func addAttachments(_ attachments: [AgentAttachment]) {
        guard !attachments.isEmpty else { return }
        var current = draft
        for attachment in attachments where !current.attachments.contains(attachment) { current.attachments.append(attachment) }
        draft = current
        requestFocus()
    }

    public func removeAttachment(_ attachment: AgentAttachment) {
        draft.attachments.removeAll { $0 == attachment }
    }

    func textChanged(_ text: String, cursor: Int) {
        if draft.text != text { draft.text = text }
        updateSuggestions(text: text, cursor: cursor)
    }

    func updateSuggestions(text: String, cursor: Int) {
        let detected = ComposerTrigger.detect(in: text, cursor: cursor)
        trigger = detected
        guard let detected else {
            clearSuggestions()
            return
        }
        switch detected.kind {
        case .command:
            suggestions = SlashCommand.matching(detected.query, in: store.commands(for: folder)).map(ComposerSuggestion.command)
            suggestionIndex = 0
        case .file:
            guard let folder else { return clearSuggestions() }
            let query = detected.query
            store.projectFiles(in: folder) { [weak self] files in
                guard let self, self.trigger == detected else { return }
                self.suggestions = FileMentions.rank(query, in: files).map(ComposerSuggestion.file)
                self.suggestionIndex = 0
            }
        }
    }

    func clearSuggestions() {
        trigger = nil
        if !suggestions.isEmpty { suggestions = [] }
    }

    func accept(_ suggestion: ComposerSuggestion) {
        guard let trigger else { return }
        let replacement: String
        switch suggestion {
        case .command(let command): replacement = "/\(command.name) "
        case .file(let path): replacement = FileMentions.mention(path) + " "
        }
        let applied = trigger.applying(replacement, to: draft.text)
        draft.text = applied.text
        cursorRequest = (focusRequest + 1, applied.cursor)
        clearSuggestions()
        requestFocus()
    }

    func neighbour(_ offset: Int) -> String? {
        let threads = store.ordered().flatMap(\.1)
        guard let threadID, let index = threads.firstIndex(where: { $0.id == threadID }) else { return threads.first?.id }
        let next = index + offset
        return threads.indices.contains(next) ? threads[next].id : nil
    }
}
