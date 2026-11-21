import AppKit
import XCTest
@testable import SwitcherKit

@MainActor
final class WindowSearchTests: XCTestCase {
    private let windows = [
        WindowSearch.Candidate(title: "Inbox — Mail", appName: "Mail"),
        WindowSearch.Candidate(title: "Quarterly report.numbers", appName: "Numbers"),
        WindowSearch.Candidate(title: "Apple", appName: "Safari"),
        WindowSearch.Candidate(title: "Report draft", appName: "Pages"),
    ]

    func testNeedsTwoCharacters() {
        XCTAssertEqual(WindowSearch.rank("r", windows, limit: 4), [])
    }

    func testTitlePrefixBeatsWordStartBeatsSubstring() {
        XCTAssertEqual(WindowSearch.rank("report", windows, limit: 4), [3, 1])
    }

    func testAppNameMatchesWordStartOnly() {
        XCTAssertEqual(WindowSearch.rank("saf", windows, limit: 4), [2])
        XCTAssertEqual(WindowSearch.rank("afari", windows, limit: 4), [])
    }

    func testCaseAndDiacriticInsensitive() {
        XCTAssertEqual(WindowSearch.rank("INBÖX", windows, limit: 4), [0])
    }

    func testSeveralWordsAcrossTitleAndApp() {
        XCTAssertEqual(WindowSearch.rank("safari apple", windows, limit: 4), [2])
    }

    func testLimit() {
        let many = (0..<10).map { WindowSearch.Candidate(title: "Doc \($0)", appName: "Editor") }
        XCTAssertEqual(WindowSearch.rank("doc", many, limit: 4), [0, 1, 2, 3])
    }
}

@MainActor
final class SwitcherLogicTests: XCTestCase {
    func testFuzzyScore() {
        XCTAssertGreaterThan(Switcher.fuzzyScore("saf", "Safari"), 0)
        XCTAssertGreaterThan(Switcher.fuzzyScore("sfr", "Safari"), 0)
        XCTAssertEqual(Switcher.fuzzyScore("xyz", "Safari"), 0)
        XCTAssertGreaterThan(Switcher.fuzzyScore("safari", "Safari"), Switcher.fuzzyScore("sfr", "Safari"))
    }

    func testExceptionMatching() {
        let prefix = ExceptionRule(bundleId: "com.parallels.*", ignoreShortcuts: .whenFullscreen)
        XCTAssertTrue(prefix.matches(bundleId: "com.parallels.desktop", title: nil))
        XCTAssertFalse(prefix.matches(bundleId: "com.vmware.fusion", title: nil))
        let titled = ExceptionRule(bundleId: "com.apple.Safari", titleContains: "debug", hide: .always)
        XCTAssertTrue(titled.matches(bundleId: "com.apple.Safari", title: "Web Inspector — Debug"))
        XCTAssertFalse(titled.matches(bundleId: "com.apple.Safari", title: "Apple"))
        XCTAssertFalse(titled.matches(bundleId: nil, title: "Debug"))
    }

    func testLenientSettingsDecoding() throws {
        let json = #"{"style": 1, "unknownKey": true, "shortcuts": []}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(SwitcherSettings.self, from: json)
        XCTAssertEqual(s.style, .appIcons)
        XCTAssertEqual(s.shortcuts.count, 2, "an empty shortcut list falls back to the defaults")
        XCTAssertEqual(s.menubarIcon, .hidden, "the separate menu bar icon is off by default")
    }

    func testDefaultShortcutsAreOptionTabAndOptionGrave() {
        let d = ShortcutConfig.defaults()
        XCTAssertEqual(d[0].holdFlags, .option)
        XCTAssertEqual(d[0].nextKey.keyCode, KeyCode.tab)
        XCTAssertEqual(d[1].nextKey.keyCode, KeyCode.grave)
        XCTAssertEqual(d[1].appsToShow, .activeApp)
    }

    func testCommandTabOverrideOnlyWhenACommandShortcutUsesIt() {
        XCTAssertTrue(SystemSwitcherKeys.wantedKeys(for: ShortcutConfig.defaults()).isEmpty)
        var cmdTab = ShortcutConfig()
        cmdTab.holdModifiers = NSEvent.ModifierFlags.command.rawValue
        XCTAssertEqual(SystemSwitcherKeys.wantedKeys(for: [cmdTab]), [.commandTab, .commandShiftTab])
        cmdTab.enabled = false
        XCTAssertTrue(SystemSwitcherKeys.wantedKeys(for: [cmdTab]).isEmpty)
    }
}

@MainActor
final class TitleReadCoalescerTests: XCTestCase {
    func testBurstForOneWindowReadsOnce() async throws {
        let coalescer = TitleReadCoalescer(delay: .milliseconds(20))
        var reads = 0
        for _ in 0..<50 { coalescer.schedule(7) { reads += 1 } }
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(reads, 1)
    }

    func testDifferentWindowsReadIndependentlyAndCanRescheduleAfterwards() async throws {
        let coalescer = TitleReadCoalescer(delay: .milliseconds(20))
        var reads: [CGWindowID] = []
        coalescer.schedule(1) { reads.append(1) }
        coalescer.schedule(2) { reads.append(2) }
        try await Task.sleep(for: .milliseconds(120))
        coalescer.schedule(1) { reads.append(1) }
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(reads.sorted(), [1, 1, 2])
    }
}
