import Combine
import Foundation
import XCastCore
import XCastKit

public enum ClaudeAvailability: Equatable, Sendable {
    case checking
    case ready
    case notInstalled
    case loggedOut
}

@MainActor
public final class AgentStore: ObservableObject {
    @Published public private(set) var threads: [AgentThread] = []
    @Published public private(set) var catalog: AgentModelCatalog
    @Published public var rateLimit: RateLimitSnapshot?
    @Published public private(set) var availability: ClaudeAvailability = .checking
    @Published public private(set) var repositories: [String] = []
    @Published public private(set) var commandsByFolder: [String: [SlashCommand]]
    private var fileCache: [String: (date: Date, files: [String])] = [:]
    private var commandFetches = Set<String>()
    public let preferences: AgentPreferences
    public let host: AgentHostClient
    public var focusedThreadID: String?
    public var onChange: () -> Void = {}

    private let files: JSONFileStore
    private var sessions: [String: AgentSession] = [:]
    private var documentsCache: [String: SearchDocument]?
    private var folderUsage: FrecencyStore
    private let semantic = SemanticIndex()
    private var searchIndex: ThreadSearchIndex?
    private var dirtyDocuments = Set<String>()
    private var documentFlush: Task<Void, Never>?
    private let suggester = FolderSuggester()

    enum FileNames {
        static let threads = "agent-threads.json"
        static let documents = "agent-search.json"
        static let folders = "agent-folders.json"
        static let models = "agent-models.json"
        static let commands = "agent-commands.json"
    }

    private let locateClaude: @MainActor (String) -> String?

    private let postNotification: @MainActor (_ title: String, _ body: String, _ identifier: String) -> Void

    public init(files: JSONFileStore, preferences: AgentPreferences, hostEndpoint: AgentHostEndpoint? = nil,
                postNotification: @escaping @MainActor (_ title: String, _ body: String, _ identifier: String) -> Void = { _, _, _ in },
                locateClaude: @escaping @MainActor (String) -> String? = { ClaudeCLI.locate(override: $0) }) {
        self.files = files
        self.postNotification = postNotification
        host = AgentHostClient(endpoint: hostEndpoint ?? .bundled(in: files.directory))
        self.locateClaude = locateClaude
        self.preferences = preferences
        catalog = files.load(AgentModelCatalog.self, from: FileNames.models) ?? .builtIn
        commandsByFolder = files.load([String: [SlashCommand]].self, from: FileNames.commands) ?? [:]
        folderUsage = files.load(FrecencyStore.self, from: FileNames.folders) ?? FrecencyStore()
        threads = files.load([AgentThread].self, from: FileNames.threads) ?? []
    }

    private func loadedDocuments() -> [String: SearchDocument] {
        if let documentsCache { return documentsCache }
        let loaded = files.load([String: SearchDocument].self, from: FileNames.documents) ?? [:]
        documentsCache = loaded
        return loaded
    }

    public func resumeLiveThreads() async {
        let live = Set(await host.connect() ?? [])
        for thread in threads where live.contains(thread.id) { session(for: thread.id)?.reattach() }
        for key in live where thread(key) == nil { host.send(.release(key: key)) }
        for thread in threads where !live.contains(thread.id) && (thread.state == .running || thread.state == .waitingForYou) {
            updateThread(thread.id) { $0.state = .interrupted }
        }
    }

    public var claudeExecutable: String? { locateClaude(preferences.claudePath) }

    public func refreshAvailability() {
        guard let executable = claudeExecutable else {
            availability = .notInstalled
            return
        }
        Task { [weak self] in
            let loggedIn = await ClaudeCLI.isLoggedIn(executable)
            self?.availability = loggedIn == false ? .loggedOut : .ready
        }
    }

    public func refreshRepositories() {
        let roots = preferences.scanRoots
        let suggester = self.suggester
        Task.detached(priority: .utility) { [weak self] in
            let found = suggester.discoverRepositories(roots: roots)
            await MainActor.run { self?.repositories = found }
        }
    }

    public func thread(_ id: String) -> AgentThread? { threads.first { $0.id == id } }

    public func session(for id: String) -> AgentSession? {
        if let session = sessions[id] { return session }
        guard thread(id) != nil else { return nil }
        let session = AgentSession(threadID: id, log: AgentThreadLog(url: logURL(id)), store: self)
        sessions[id] = session
        return session
    }

    private func logURL(_ id: String) -> URL {
        files.directory.appendingPathComponent("Agents", isDirectory: true).appendingPathComponent("\(id).jsonl")
    }

    public var attachmentsDirectory: URL { files.directory.appendingPathComponent("AgentAttachments", isDirectory: true) }

    public func commands(for folder: String?) -> [SlashCommand] {
        if let folder, let commands = commandsByFolder[folder] { return commands }
        return commandsByFolder.values.max { $0.count < $1.count } ?? []
    }

    public func refreshCommands(for folder: String) {
        guard let executable = claudeExecutable, commandFetches.insert(folder).inserted else { return }
        Task { [weak self] in
            let commands = await ClaudeCLI.fetchCommands(executable, in: folder)
            self?.commandFetches.remove(folder)
            if !commands.isEmpty { self?.updateCommands(commands, for: folder) }
        }
    }

    func updateCommands(_ commands: [SlashCommand], for folder: String) {
        guard commandsByFolder[folder] != commands else { return }
        commandsByFolder[folder] = commands
        files.saveInBackground(commandsByFolder, to: FileNames.commands)
    }

    public func projectFiles(in folder: String, completion: @escaping @MainActor ([String]) -> Void) {
        if let cached = fileCache[folder], Date().timeIntervalSince(cached.date) < 30 {
            completion(cached.files)
            return
        }
        Task { [weak self] in
            let found = await ProjectFiles.list(in: folder)
            self?.fileCache[folder] = (Date(), found)
            completion(found)
        }
    }

    @discardableResult
    public func startThread(in folder: String, prompt: String, attachments: [AgentAttachment] = [], options: LaunchOptions) -> AgentThread {
        let now = Date()
        let titleSource = prompt.isEmpty ? (attachments.first?.name ?? "Attachment") : prompt
        var thread = AgentThread(folder: folder, title: AgentTitle.from(prompt: titleSource), options: options, createdAt: now)
        thread.lastViewedAt = now
        threads.insert(thread, at: 0)
        folderUsage.record(folder, at: now)
        files.saveInBackground(folderUsage, to: FileNames.folders)
        preferences.remember(options, for: folder)
        save()
        session(for: thread.id)?.send(prompt, attachments: attachments)
        thread = self.thread(thread.id) ?? thread
        return thread
    }

    public func updateThread(_ id: String, _ change: (inout AgentThread) -> Void) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        let before = threads[index]
        change(&threads[index])
        guard threads[index] != before else { return }
        if threads[index].title != before.title { searchIndex = nil }
        save()
    }

    public func setOptions(_ options: LaunchOptions, for id: String) {
        updateThread(id) { $0.options = options }
        if let folder = thread(id)?.folder { preferences.remember(options, for: folder) }
        sessions[id]?.apply(options)
    }

    public func markViewed(_ id: String) {
        updateThread(id) { $0.lastViewedAt = Date() }
    }

    public func setDone(_ id: String, _ done: Bool) {
        updateThread(id) { $0.doneAt = done ? Date() : nil; if !done { $0.updatedAt = Date() } }
    }

    public func setArchived(_ id: String, _ archived: Bool) {
        if archived { sessions[id]?.shutdown() }
        updateThread(id) { $0.archivedAt = archived ? Date() : nil }
    }

    public func togglePinned(_ id: String) {
        updateThread(id) { $0.isPinned.toggle() }
    }

    public func rename(_ id: String, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateThread(id) { $0.title = trimmed; $0.titleIsGenerated = true }
    }

    public func delete(_ id: String) {
        sessions[id]?.shutdown()
        sessions[id]?.deleteLog()
        sessions[id] = nil
        AgentThreadLog(url: logURL(id)).delete()
        threads.removeAll { $0.id == id }
        var docs = loadedDocuments()
        docs[id] = nil
        documentsCache = docs
        semantic.remove(id)
        searchIndex = nil
        save()
        files.saveInBackground(docs, to: FileNames.documents)
    }

    func finishTurn(_ id: String, outcome: TurnOutcome, transcript: Transcript, at now: Date) {
        let isFirstTurn = transcript.userMessages.count == 1
        updateThread(id) { thread in
            thread.state = outcome.isError ? .failed : (transcript.pendingPermissions.isEmpty ? .idle : .waitingForYou)
            thread.finishedAt = now
            thread.updatedAt = now
            thread.costUSD = transcript.totalCostUSD
            thread.touchedFiles = transcript.touchedFiles
            thread.lastMessage = String((outcome.isError ? outcome.text : (transcript.lastAssistantText ?? outcome.text)).prefix(400))
            if focusedThreadID == id { thread.lastViewedAt = now }
        }
        notify(id, outcome.isError ? "Stopped with an error" : "Finished")
        if isFirstTurn { generateTitleIfWanted(id, prompt: transcript.userMessages.first ?? "") }
    }

    private func generateTitleIfWanted(_ id: String, prompt: String) {
        guard preferences.autoTitles, let executable = claudeExecutable, let thread = thread(id), !thread.titleIsGenerated else { return }
        let model = preferences.titleModel
        Task { [weak self] in
            guard let title = await ClaudeCLI.generateTitle(executable, model: model, prompt: prompt, folder: thread.folder) else { return }
            self?.updateThread(id) { thread in
                guard !thread.titleIsGenerated else { return }
                thread.title = title
                thread.titleIsGenerated = true
            }
        }
    }

    func notify(_ id: String, _ message: String) {
        guard preferences.notifies, let thread = thread(id), focusedThreadID != id else { return }
        postNotification(thread.title, "\(message) · \(thread.folderName)", "agent-\(id)")
    }

    func concurrencyRefusal() -> String? {
        let running = sessions.values.filter(\.isTurnActive).count
        guard running >= preferences.maxConcurrentThreads else { return nil }
        return "\(running) threads are already working. Wait for one to finish, or raise the limit in Settings → Agents."
    }

    func updateCatalog(_ catalog: AgentModelCatalog) {
        guard catalog != self.catalog else { return }
        self.catalog = catalog
        files.saveInBackground(catalog, to: FileNames.models)
    }

    func transcriptChanged(_ id: String) {
        dirtyDocuments.insert(id)
        publishActivity()
        guard documentFlush == nil else { return }
        documentFlush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.flushDocuments()
        }
    }

    private var activityPublish: Task<Void, Never>?

    private func publishActivity() {
        guard activityPublish == nil else { return }
        activityPublish = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.activityPublish = nil
            self?.objectWillChange.send()
            self?.onChange()
        }
    }

    private func flushDocuments() {
        documentFlush = nil
        guard !dirtyDocuments.isEmpty else { return }
        var docs = loadedDocuments()
        for id in dirtyDocuments {
            guard let session = sessions[id], let thread = thread(id) else { continue }
            let doc = SearchDocument(threadID: id, transcript: session.transcript)
            docs[id] = doc
            semantic.update(threadID: id, text: thread.title + "\n" + doc.semanticText)
        }
        documentsCache = docs
        dirtyDocuments.removeAll()
        searchIndex = nil
        files.saveInBackground(docs, to: FileNames.documents)
    }

    private func semanticText(_ thread: AgentThread, documents docs: [String: SearchDocument]) -> String {
        thread.title + "\n" + (docs[thread.id]?.semanticText ?? "")
    }

    private func save() {
        files.saveInBackground(threads, to: FileNames.threads)
        onChange()
    }

    public var runningCount: Int { threads.filter { $0.state == .running }.count }

    public func ordered(now: Date = Date(), includeArchived: Bool = false) -> [(Attention, [AgentThread])] {
        let visible = includeArchived ? threads : threads.filter { !$0.isArchived }
        return AttentionRanking.ordered(visible, now: now) { [folderUsage] in folderUsage.score(for: $0, now: now) }
    }

    public func search(_ query: String, now: Date = Date()) -> [AgentThread] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return ordered(now: now).flatMap(\.1) }
        if searchIndex == nil {
            let docs = loadedDocuments()
            for thread in threads { semantic.update(threadID: thread.id, text: semanticText(thread, documents: docs)) }
            searchIndex = ThreadSearchIndex(threads: threads, documents: docs)
        }
        guard let index = searchIndex else { return [] }
        let similarity = semantic.similarities(to: trimmed)
        return ThreadSearch.rank(threads, query: trimmed, index: index, now: now) { similarity[$0] }
    }

    public func folderSuggestions(for query: String) -> [FolderSuggestion] {
        suggester.suggestions(for: query, recents: folderUsage, repositories: repositories)
    }

    public func completion(for query: String, suggestion: FolderSuggestion) -> String {
        suggester.completion(for: query, suggestion: suggestion)
    }

    public func expandPath(_ typed: String) -> String {
        suggester.expand(typed.trimmingCharacters(in: .whitespaces))
    }

    public func releaseMemory() {
        semantic.releaseMemory()
        searchIndex = nil
        fileCache.removeAll()
        if dirtyDocuments.isEmpty { documentsCache = nil }
        for (id, session) in sessions where !session.isTurnActive && !session.isProcessAlive && id != focusedThreadID {
            sessions.removeValue(forKey: id)
        }
    }

    public func shutdown() {
        sessions.values.forEach { $0.releaseForQuit() }
        flushDocuments()
        files.flushPendingWrites()
        host.disconnect()
    }
}
