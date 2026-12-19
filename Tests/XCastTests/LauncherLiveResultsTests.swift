import SwiftUI
import Testing
@testable import XCast

@MainActor
struct LauncherLiveResultsTests {
    @Test func liveUpdatesPreserveSectionOrderAndUnchangedRows() throws {
        let pinned = ResultItem(id: "pin", title: "Pinned", icon: .symbol("star", .yellow), actions: [])
        let before = metric("34")
        let original = [ResultSection(id: "results", title: "Results", items: [pinned, before])]
        let updated = try #require(LauncherViewModel.replacingLiveResults(in: original, with: [before.id: metric("35")]))
        #expect(updated.map(\.id) == ["results"])
        #expect(updated[0].items.map(\.id) == ["pin", before.id])
        #expect(updated[0].items[1].style == metric("35").style)
        #expect(LauncherViewModel.replacingLiveResults(in: updated, with: [before.id: metric("35")]) == nil)
    }

    private func metric(_ value: String) -> ResultItem {
        var item = ResultItem(id: "module:monitor:cpu", title: "CPU", icon: .symbol("cpu", .gray), actions: [])
        item.style = .metric(value: value, caption: "CPU", symbol: "cpu", color: .gray)
        return item
    }
}
