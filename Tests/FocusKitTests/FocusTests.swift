import XCastKit
import XCTest
@testable import FocusKit

@MainActor
final class ScheduleAndFormatTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    private func at(_ minute: Int) -> Date {
        let hour = calendar.date(from: DateComponents(timeZone: calendar.timeZone, year: 2026, month: 10, day: 18, hour: 8))!
        return hour.addingTimeInterval(TimeInterval(minute * 60))
    }

    func testSyncSchedule() {
        func slice(_ m: Int) -> SyncSlice { SyncSchedule.slice(at: at(m), workMinutes: 25, breakMinutes: 5, calendar: calendar) }
        XCTAssertEqual(slice(10), SyncSlice(kind: .tomato, start: at(0), end: at(25)))
        XCTAssertEqual(slice(25), SyncSlice(kind: .shortBreak, start: at(25), end: at(30)))
        XCTAssertEqual(slice(40), SyncSlice(kind: .tomato, start: at(30), end: at(55)))
        XCTAssertEqual(slice(58), SyncSlice(kind: .shortBreak, start: at(55), end: at(60)))
        XCTAssertEqual(slice(0).end, at(25))
    }

    func testClockFormat() {
        XCTAssertEqual(ClockFormat.clock(25 * 60), "25:00")
        XCTAssertEqual(ClockFormat.clock(-75), "+1:15")
        XCTAssertEqual(ClockFormat.menu(25 * 60, hideSeconds: true), "25m")
        XCTAssertEqual(ClockFormat.menu(30, hideSeconds: true), "<1m")
    }

    func testHostsFile() throws {
        XCTAssertEqual(HostsFile.normalize("HTTPS://Twitter.com/home"), "twitter.com")
        XCTAssertNil(HostsFile.normalize("localhost"))
        let original = "127.0.0.1 localhost\n"
        let blocked = try HostsFile.updated(original, sites: ["twitter.com"], enabled: true)
        XCTAssertTrue(blocked.contains("127.0.0.1 twitter.com"))
        XCTAssertTrue(blocked.contains("127.0.0.1 www.twitter.com"))
        XCTAssertTrue(blocked.contains("127.0.0.1 localhost"))
        let cleared = try HostsFile.updated(blocked, sites: ["twitter.com"], enabled: false)
        XCTAssertFalse(cleared.contains("XCAST-FOCUS"))
        XCTAssertTrue(cleared.contains("localhost"))
        let twice = try HostsFile.updated(blocked, sites: ["news.ycombinator.com"], enabled: true)
        XCTAssertEqual(twice.components(separatedBy: HostsFile.begin).count, 2)
    }

    func testMalformedBlocksNeverDiscardUnrelatedLines() throws {
        let block = "\(HostsFile.begin)\r\nx\r\n\(HostsFile.end)\r\n"
        XCTAssertEqual(try HostsFile.strip("a\r\n" + block + block + "b"), "a\r\nb")
        for text in [HostsFile.begin + "\nunrelated", HostsFile.end, HostsFile.begin + "\n" + block, HostsFile.legacyBegin + "\n" + HostsFile.end] {
            XCTAssertThrowsError(try HostsFile.updated(text, sites: [], enabled: false))
        }
    }

    func testStripsLegacyBlock() {
        let legacy = "127.0.0.1 localhost\n# TOMATO2-BEGIN\n127.0.0.1 x.com\n# TOMATO2-END\n"
        XCTAssertEqual(try HostsFile.strip(legacy), "127.0.0.1 localhost\n")
    }

    func testMonday() {
        let monday = WeekMath.monday(of: at(0), calendar: calendar)
        XCTAssertEqual(calendar.component(.weekday, from: monday), 2)
    }
}

@MainActor
final class LauncherParsingTests: XCTestCase {
    func testQuickStart() {
        XCTAssertTrue(FocusModule.parseQuickStart("focus 25")! == (.tomato, 25))
        XCTAssertTrue(FocusModule.parseQuickStart("Tomato 50")! == (.tomato, 50))
        XCTAssertTrue(FocusModule.parseQuickStart("pomodoro 30 min")! == (.tomato, 30))
        XCTAssertTrue(FocusModule.parseQuickStart("break 5")! == (.shortBreak, 5))
        XCTAssertTrue(FocusModule.parseQuickStart("long break 20m")! == (.longBreak, 20))
        XCTAssertTrue(FocusModule.parseQuickStart("start focus for 45 minutes")! == (.tomato, 45))
        XCTAssertNil(FocusModule.parseQuickStart("focus"))
        XCTAssertNil(FocusModule.parseQuickStart("focus 0"))
        XCTAssertNil(FocusModule.parseQuickStart("focus 500"))
        XCTAssertNil(FocusModule.parseQuickStart("break 200"))
    }

    func testGoal() {
        XCTAssertEqual(FocusModule.parseGoal("goal Write the report"), "Write the report")
        XCTAssertEqual(FocusModule.parseGoal("focus goal: Inbox zero"), "Inbox zero")
        XCTAssertNil(FocusModule.parseGoal("goal"))
        XCTAssertNil(FocusModule.parseGoal("goals"))
    }
}

@MainActor
final class FocusModelTests: XCTestCase {
    private var defaults: PreferenceStore!
    private let suite = "focus.tests.\(UUID().uuidString)"

    override func setUp() async throws {
        defaults = PreferenceStore.isolated(named: suite)
    }

    override func tearDown() async throws {
        defaults.reset()
    }

    func testStartPauseStopAndPersistence() {
        let model = FocusModel(defaults: defaults, storage: nil)
        XCTAssertEqual(model.headerTitle, "Next: Focus (25m)")
        model.start(.tomato, minutes: 50)
        XCTAssertEqual(model.phase, .tomato)
        XCTAssertEqual(model.planned, 50 * 60)
        model.togglePause()
        XCTAssertTrue(model.isPaused)
        XCTAssertEqual(model.headerTitle, "Paused")

        let restored = FocusModel(defaults: defaults, storage: nil)
        XCTAssertEqual(restored.phase, .tomato)
        XCTAssertTrue(restored.isPaused)

        model.stop()
        XCTAssertNil(model.phase)
        XCTAssertNil(defaults.data(forKey: FocusModel.runningKey))
    }

    func testSettingsSaved() {
        let model = FocusModel(defaults: defaults, storage: nil)
        model.tomatoMinutes = 40
        model.showStatusItem = false
        let again = FocusModel(defaults: defaults, storage: nil)
        XCTAssertEqual(again.tomatoMinutes, 40)
        XCTAssertFalse(again.showStatusItem)
    }
}
