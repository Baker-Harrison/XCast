import Foundation
import Testing
import XCastCore
@testable import AgentsKit

struct RankingAndSearchTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    func thread(_ title: String, folder: String = "/Users/me/Developer/XCast", state: AgentRunState = .idle,
                updatedHoursAgo: Double = 1, finished: Bool = false, viewed: Bool = true) -> AgentThread {
        var thread = AgentThread(id: title, folder: folder, title: title, options: .standard,
                                 createdAt: now.addingTimeInterval(-updatedHoursAgo * 3600 - 60))
        thread.state = state
        thread.updatedAt = now.addingTimeInterval(-updatedHoursAgo * 3600)
        thread.lastViewedAt = viewed ? now : now.addingTimeInterval(-100 * 3600)
        if finished { thread.finishedAt = thread.updatedAt }
        return thread
    }

    @Test func threadsThatNeedYouOutrankNewerFinishedWork() {
        let waiting = thread("waiting", state: .waitingForYou, updatedHoursAgo: 20)
        let finished = thread("finished", updatedHoursAgo: 0.1, finished: true, viewed: false)
        let groups = AttentionRanking.ordered([finished, waiting], now: now)
        #expect(groups.map(\.0) == [.needsYou, .review])
    }

    @Test func attentionFollowsWhatHappenedToTheThread() {
        #expect(AttentionRanking.attention(of: thread("a", state: .running), now: now) == .working)
        #expect(AttentionRanking.attention(of: thread("b", state: .failed), now: now) == .needsYou)
        #expect(AttentionRanking.attention(of: thread("c", finished: true, viewed: false), now: now) == .review)
        #expect(AttentionRanking.attention(of: thread("d", finished: true, viewed: true), now: now) == .recent)
        #expect(AttentionRanking.attention(of: thread("e", updatedHoursAgo: 100), now: now) == .done)
        var pinned = thread("f", updatedHoursAgo: 100)
        pinned.isPinned = true
        #expect(AttentionRanking.attention(of: pinned, now: now) == .recent)
        var marked = thread("g", state: .running)
        marked.doneAt = now
        #expect(AttentionRanking.attention(of: marked, now: now) == .done)
        marked.archivedAt = now
        #expect(AttentionRanking.attention(of: marked, now: now) == .archived)
    }

    @Test func searchFindsAThreadFromRememberedWordsInsideTheConversation() {
        let capture = thread("Fix inset", folder: "/Users/me/Developer/XCast")
        let login = thread("Auth refactor", folder: "/Users/me/Developer/Web")
        let documents = [
            capture.id: SearchDocument(threadID: capture.id, prompts: "the screenshot border looks wrong on retina displays",
                                       tools: "~/Developer/XCast/Sources/Modules/Capture/CaptureChrome.swift"),
            login.id: SearchDocument(threadID: login.id, prompts: "move the login form to the new session API"),
        ]
        let index = ThreadSearchIndex(threads: [capture, login], documents: documents)
        #expect(ThreadSearch.rank([capture, login], query: "screenshots border", index: index, now: now).first?.id == capture.id)
        #expect(ThreadSearch.rank([capture, login], query: "capturechrome", index: index, now: now).first?.id == capture.id)
        #expect(ThreadSearch.rank([capture, login], query: "login sess", index: index, now: now).first?.id == login.id)
        #expect(ThreadSearch.rank([capture, login], query: "kubernetes", index: index, now: now).isEmpty)
    }

    @Test func naturalFiltersNarrowByStatusDateAndFolder() {
        let running = thread("Running one", state: .running)
        let old = thread("Old one", folder: "/Users/me/Developer/Web", updatedHoursAgo: 24 * 20)
        let index = ThreadSearchIndex(threads: [running, old], documents: [:])
        #expect(ThreadSearch.rank([running, old], query: "is:running", index: index, now: now).map(\.id) == [running.id])
        #expect(ThreadSearch.rank([running, old], query: "one last week", index: index, now: now).map(\.id) == [running.id])
        #expect(ThreadSearch.rank([running, old], query: "one in web", index: index, now: now).map(\.id) == [old.id])
    }

    @Test func folderWordsThatMatchNoFolderStaySearchText() {
        let query = SearchQuery.parse("bug in parser", now: now)
        #expect(query.folder == "parser")
        let parser = thread("Parser bug")
        let index = ThreadSearchIndex(threads: [parser], documents: [:])
        #expect(ThreadSearch.rank([parser], query: "bug in parser", index: index, now: now).map(\.id) == [parser.id])
    }

    @Test func semanticSimilarityCanSurfaceAThreadWithNoSharedWords() {
        let a = thread("Alpha")
        let b = thread("Beta")
        let index = ThreadSearchIndex(threads: [a, b], documents: [:])
        let ranked = ThreadSearch.rank([a, b], query: "zzz qqq", index: index, now: now) { $0 == b.id ? 0.9 : 0.1 }
        #expect(ranked.map(\.id) == [b.id])
    }

    @Test @MainActor func semanticIndexDefersEmbeddingLoadUntilMultiWordSearchAndReleasesOnDemand() {
        let index = SemanticIndex()
        index.update(threadID: "a", text: "Fix screenshot border on retina displays")
        #expect(!index.isLoaded)
        #expect(index.similarities(to: "screenshot").isEmpty)
        #expect(!index.isLoaded)
        _ = index.similarities(to: "retina display")
        index.releaseMemory()
        #expect(!index.isLoaded)
    }
}

struct FolderSuggestionTests {
    struct FakeDisk: DirectoryListing {
        let tree: [String: [String]]
        let repos: Set<String>
        func subdirectories(of path: String) -> [String] { tree[path] ?? [] }
        func isDirectory(_ path: String) -> Bool { tree[path] != nil || tree.values.contains { $0.contains(path) } }
        func containsGitRepository(_ path: String) -> Bool { repos.contains(path) }
    }

    let disk = FakeDisk(tree: [
        "/h": ["/h/Developer", "/h/Documents", "/h/.config"],
        "/h/Developer": ["/h/Developer/XCast", "/h/Developer/Web", "/h/Developer/clients"],
        "/h/Developer/clients": ["/h/Developer/clients/acme"],
        "/h/Developer/XCast": [], "/h/Developer/Web": [], "/h/Developer/clients/acme": [], "/h/Documents": [],
    ], repos: ["/h/Developer/XCast", "/h/Developer/Web", "/h/Developer/clients/acme"])

    var suggester: FolderSuggester { FolderSuggester(listing: disk, home: "/h") }

    @Test func discoversRepositoriesUnderScanRoots() {
        let repos = suggester.discoverRepositories(roots: ["~/Developer"])
        #expect(Set(repos) == ["/h/Developer/XCast", "/h/Developer/Web", "/h/Developer/clients/acme"])
    }

    @Test func emptyQueryShowsRecentFoldersFirst() {
        var recents = FrecencyStore()
        recents.record("/h/Developer/Web")
        let result = suggester.suggestions(for: "", recents: recents, repositories: ["/h/Developer/XCast", "/h/Developer/Web"])
        #expect(result.map(\.path) == ["/h/Developer/Web", "/h/Developer/XCast"])
        #expect(result.first?.kind == .recent)
    }

    @Test func typedPathsCompleteLikeAShell() {
        let result = suggester.suggestions(for: "~/Dev", recents: FrecencyStore(), repositories: [])
        #expect(result.map(\.path) == ["/h/Developer"])
        #expect(suggester.completion(for: "~/Dev", suggestion: result[0]) == "~/Developer/")
        let children = suggester.suggestions(for: "~/Developer/", recents: FrecencyStore(), repositories: [])
        #expect(children.map(\.path) == ["/h/Developer", "/h/Developer/XCast", "/h/Developer/Web", "/h/Developer/clients"])
        #expect(children.first?.kind == .typed)
    }

    @Test func hiddenFoldersOnlyAppearWhenAskedFor() {
        #expect(!suggester.suggestions(for: "~/", recents: FrecencyStore(), repositories: []).contains { $0.path == "/h/.config" })
        #expect(suggester.suggestions(for: "~/.c", recents: FrecencyStore(), repositories: []).map(\.path) == ["/h/.config"])
    }

    @Test func bareWordsFuzzyMatchKnownFolders() {
        let result = suggester.suggestions(for: "xca", recents: FrecencyStore(), repositories: ["/h/Developer/XCast", "/h/Developer/Web"])
        #expect(result.map(\.path) == ["/h/Developer/XCast"])
    }
}
