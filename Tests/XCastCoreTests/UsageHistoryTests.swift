import XCTest
@testable import XCastCore

final class UsageHistoryTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private func date(day: Int = 4, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func context(_ now: Date, app: String? = nil) -> UsageContext {
        UsageContext(now: now, frontApp: app, calendar: calendar)
    }

    func testLearnedQueryBoostsPickedItemOverOthers() {
        var history = UsageHistory()
        for day in 1...3 { history.record("chrome", query: "ch", context: context(date(day: day, hour: 10))) }
        let boosts = history.boosts(query: "ch", context: context(date(day: 4, hour: 10)))
        XCTAssertGreaterThan(boosts["chrome"] ?? 0, 0.3)
        XCTAssertNil(boosts["charts"])
    }

    func testPrefixOfLearnedQueryStillBoosts() {
        var history = UsageHistory()
        history.record("chrome", query: "chrome", context: context(date(hour: 10)))
        XCTAssertGreaterThan(history.boosts(query: "chr", context: context(date(hour: 10)))["chrome"] ?? 0, 0)
    }

    func testQueryMatchingIsCaseAndWhitespaceInsensitive() {
        var history = UsageHistory()
        history.record("chrome", query: "  CH ", context: context(date(hour: 10)))
        XCTAssertEqual(history.events.first?.query, "ch")
        XCTAssertGreaterThan(history.learnedStrength(query: "ch", context: context(date(hour: 10)))["chrome"] ?? 0, 0)
    }

    func testBoostIsBounded() {
        var history = UsageHistory()
        for day in 1...30 { history.record("chrome", query: "ch", context: context(date(day: day % 28 + 1, hour: 10), app: "x")) }
        let boost = history.boosts(query: "ch", context: context(date(day: 28, hour: 10, minute: 5), app: "x"))["chrome"] ?? 0
        XCTAssertLessThanOrEqual(boost, 0.85)
    }

    func testTimeOfDayFavorsHabitualHour() {
        var history = UsageHistory()
        for day in 1...5 { history.record("standup", query: "", context: context(date(day: day, hour: 9))) }
        let morning = history.boosts(query: "", context: context(date(day: 8, hour: 9)))["standup"] ?? 0
        let evening = history.boosts(query: "", context: context(date(day: 8, hour: 21)))["standup"] ?? 0
        XCTAssertGreaterThan(morning, evening)
    }

    func testFrontAppContextBoostsItemsLaunchedFromIt() {
        var history = UsageHistory()
        for day in 1...4 { history.record("simulator", query: "", context: context(date(day: day, hour: 10), app: "xcode")) }
        let inXcode = history.boosts(query: "", context: context(date(day: 8, hour: 15), app: "xcode"))["simulator"] ?? 0
        let inMail = history.boosts(query: "", context: context(date(day: 8, hour: 15), app: "mail"))["simulator"] ?? 0
        XCTAssertGreaterThan(inXcode, inMail)
    }

    func testSequenceBoostsFollowUpWithinWindowOnly() {
        var history = UsageHistory()
        for day in 1...3 {
            history.record("editor", query: "", context: context(date(day: day, hour: 10)))
            history.record("terminal", query: "", context: context(date(day: day, hour: 10, minute: 1)))
        }
        history.record("editor", query: "", context: context(date(day: 4, hour: 10)))
        let soon = history.boosts(query: "", context: context(date(day: 4, hour: 10, minute: 5)))["terminal"] ?? 0
        let late = history.boosts(query: "", context: context(date(day: 4, hour: 14)))["terminal"] ?? 0
        XCTAssertGreaterThan(soon, late)
    }

    func testOldEventsDecay() {
        var fresh = UsageHistory()
        fresh.record("a", query: "x", context: context(date(day: 20, hour: 10)))
        var stale = UsageHistory()
        stale.record("a", query: "x", context: context(date(day: 1, hour: 10)))
        let now = context(date(day: 28, hour: 10))
        XCTAssertGreaterThan(fresh.boosts(query: "x", context: now)["a"] ?? 0, stale.boosts(query: "x", context: now)["a"] ?? 0)
    }

    func testPruningCapsEventsAndDropsStaleQueries() {
        var history = UsageHistory()
        let old = context(date(day: 1, hour: 10))
        history.record("a", query: "typed", context: old)
        let later = UsageContext(now: old.now.addingTimeInterval(UsageHistory.queryRetention + 86_400), calendar: calendar)
        history.record("b", query: "new", context: later)
        XCTAssertEqual(history.events.first?.query, "")
        XCTAssertEqual(history.events.last?.query, "new")
        for _ in 0..<(UsageHistory.maxEvents + 10) { history.record("c", query: "", context: later) }
        XCTAssertEqual(history.events.count, UsageHistory.maxEvents)
    }

    func testRemoveAndClear() {
        var history = UsageHistory()
        history.record("a", query: "x", context: context(date(hour: 10)))
        history.record("b", query: "y", context: context(date(hour: 10)))
        history.remove("a")
        XCTAssertEqual(history.events.map(\.id), ["b"])
        history.clear()
        XCTAssertTrue(history.events.isEmpty)
    }

    func testPredictionsUseContextAndFallBackToFrecency() {
        var history = UsageHistory()
        var frecency = FrecencyStore()
        let base = date(day: 1, hour: 9)
        for day in 1...4 {
            let when = date(day: day, hour: 9)
            history.record("standup", query: "", context: context(when))
            frecency.record("standup", at: when)
        }
        frecency.record("music", at: base)
        frecency.record("music", at: base)
        frecency.record("music", at: base)
        let morning = history.predictions(context: context(date(day: 5, hour: 9)), frecency: frecency, limit: 2)
        XCTAssertEqual(morning.first, "standup")
        XCTAssertTrue(morning.contains("music"))
        XCTAssertTrue(UsageHistory().predictions(context: context(base), frecency: FrecencyStore(), limit: 5).isEmpty)
    }

    func testCodableRoundTrip() throws {
        var history = UsageHistory()
        history.record("a", query: "x", context: context(date(hour: 10), app: "app"))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(UsageHistory.self, from: encoder.encode(history)), history)
    }

    func testRankingSignalsMatchSeparateQueries() {
        var history = UsageHistory()
        for day in 1...3 { history.record("chrome", query: "ch", context: context(date(day: day, hour: 10, minute: 20))) }
        history.record("mail", query: "ma", context: context(date(day: 3, hour: 22, minute: 50), app: "x"))
        let now = context(date(day: 4, hour: 10, minute: 5))
        let combined = history.rankingSignals(query: "ch", context: now)
        XCTAssertEqual(combined.boosts, history.boosts(query: "ch", context: now))
        XCTAssertEqual(combined.learned, history.learnedStrength(query: "ch", context: now))
    }
}
