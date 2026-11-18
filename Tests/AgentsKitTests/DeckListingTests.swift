import Foundation
import Testing
@testable import AgentsKit

struct DeckListingTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    func thread(_ title: String) -> AgentThread {
        AgentThread(id: title, folder: "/p/XCast", title: title, options: .standard, createdAt: now)
    }

    @Test func emptyPromptShowsTheInboxWithDoneFolded() {
        let ordered: [(Attention, [AgentThread])] = [(.needsYou, [thread("a")]), (.recent, [thread("b")]), (.done, [thread("c"), thread("d")])]
        let rows = DeckListing.homeRows(prompt: "", ordered: ordered, matches: [], showsDone: false)
        #expect(rows.map(\.id) == ["label:Needs You", "thread:a", "label:Recent", "thread:b", "show-done"])
        #expect(rows.last == .showDone(count: 2))
        #expect(DeckListing.defaultSelection(prompt: "", rows: rows) == 1)
        let expanded = DeckListing.homeRows(prompt: "", ordered: ordered, matches: [], showsDone: true)
        #expect(expanded.suffix(3).map(\.id) == ["label:Done", "thread:c", "thread:d"])
    }

    @Test func typingOffersANewThreadAndMatchingThreads() {
        let rows = DeckListing.homeRows(prompt: "capture border", ordered: [], matches: [thread("a")], showsDone: false)
        #expect(rows.map(\.id) == ["start", "label:Matching threads", "thread:a"])
        #expect(rows.first == .start(prompt: "capture border"))
    }

    @Test func shortQueriesSelectTheBestMatchWhileLongPromptsSelectStart() {
        let short = DeckListing.homeRows(prompt: "capture", ordered: [], matches: [thread("a")], showsDone: false)
        #expect(DeckListing.defaultSelection(prompt: "capture", rows: short) == 2)
        let long = "make the capture border crisp on retina screens"
        let rows = DeckListing.homeRows(prompt: long, ordered: [], matches: [thread("a")], showsDone: false)
        #expect(DeckListing.defaultSelection(prompt: long, rows: rows) == 0)
        let none = DeckListing.homeRows(prompt: "capture", ordered: [], matches: [], showsDone: false)
        #expect(DeckListing.defaultSelection(prompt: "capture", rows: none) == 0)
    }

    @Test func movingSkipsLabelsAndStopsAtTheEnds() {
        let rows = DeckListing.homeRows(prompt: "x", ordered: [], matches: [thread("a"), thread("b")], showsDone: false)
        #expect(DeckListing.moved(0, by: 1, in: rows) == 2)
        #expect(DeckListing.moved(2, by: -1, in: rows) == 0)
        #expect(DeckListing.moved(3, by: 1, in: rows) == 3)
        #expect(DeckListing.moved(nil, by: 1, in: rows) == 0)
    }

    @Test func foldersAreGroupedUnderTheirKind() {
        let rows = DeckListing.folderRows([
            FolderSuggestion(path: "/a", kind: .recent), FolderSuggestion(path: "/b", kind: .recent),
            FolderSuggestion(path: "/c", kind: .repository),
        ])
        #expect(rows.map(\.id) == ["label:Recent", "folder:/a", "folder:/b", "label:Repositories", "folder:/c"])
    }
}
