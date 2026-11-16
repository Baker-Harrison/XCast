import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import XCastCore

@MainActor
final class FuzzyMatcherTests: XCTestCase {
    func testExactAndPrefixRankAboveSubstring() throws {
        let exact = try XCTUnwrap(FuzzyMatcher.match("safari", in: "Safari"))
        let prefix = try XCTUnwrap(FuzzyMatcher.match("saf", in: "Safari"))
        let word = try XCTUnwrap(FuzzyMatcher.match("code", in: "Visual Studio Code"))
        let inner = try XCTUnwrap(FuzzyMatcher.match("ari", in: "Safari"))
        XCTAssertEqual(exact.score, 1)
        XCTAssertGreaterThan(prefix.score, word.score)
        XCTAssertGreaterThan(word.score, inner.score)
    }

    func testAcronymMatch() throws {
        let m = try XCTUnwrap(FuzzyMatcher.match("vsc", in: "Visual Studio Code"))
        XCTAssertEqual(m.matchedIndices, [0, 7, 14])
    }

    func testNoMatch() {
        XCTAssertNil(FuzzyMatcher.match("xyz", in: "Safari"))
    }

    func testSubsequenceRanksBelowSubstring() throws {
        let sub = try XCTUnwrap(FuzzyMatcher.match("term", in: "Terminal"))
        let seq = try XCTUnwrap(FuzzyMatcher.match("trml", in: "Terminal"))
        XCTAssertGreaterThan(sub.score, seq.score)
    }

    func testQueryWithSpaces() {
        XCTAssertNotNil(FuzzyMatcher.match("sys set", in: "System Settings"))
    }

    func testBestScoreUsesKeywords() throws {
        let score = try XCTUnwrap(FuzzyMatcher.bestScore("pref", candidates: ["System Settings", "Preferences"]))
        XCTAssertGreaterThan(score, 0.5)
    }
}

@MainActor
final class CalculatorTests: XCTestCase {
    private func value(_ s: String) -> Double? { Calculator.evaluate(s)?.value }

    func testArithmetic() {
        XCTAssertEqual(value("1 + 2 * 3"), 7)
        XCTAssertEqual(value("(1 + 2) * 3"), 9)
        XCTAssertEqual(value("2^10"), 1024)
        XCTAssertEqual(value("2**3"), 8)
        XCTAssertEqual(value("-2^2"), -4)
        XCTAssertEqual(value("10 / 4"), 2.5)
        XCTAssertEqual(value("7 mod 3"), 1)
        XCTAssertEqual(value("5!"), 120)
        XCTAssertEqual(value("1e3 + 1"), 1001)
    }

    func testFunctionsAndConstants() throws {
        XCTAssertEqual(value("sqrt(16)"), 4)
        XCTAssertEqual(try XCTUnwrap(value("sin(90)")), 1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(value("2pi")), 2 * Double.pi, accuracy: 1e-12)
        XCTAssertEqual(value("max(3, 9, 4)"), 9)
        XCTAssertEqual(value("round(3.14159, 2)"), 3.14)
    }

    func testPercentages() throws {
        XCTAssertEqual(try XCTUnwrap(value("20% of 150")), 30, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(value("100 + 10%")), 110, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(value("200 - 25%")), 150, accuracy: 1e-9)
    }

    func testRejectsNonExpressions() {
        XCTAssertNil(Calculator.evaluate("42"))
        XCTAssertNil(Calculator.evaluate("pi"))
        XCTAssertNil(Calculator.evaluate("safari"))
        XCTAssertNil(Calculator.evaluate("1password"))
        XCTAssertNil(Calculator.evaluate("1 / 0"))
        XCTAssertNil(Calculator.evaluate("2 +"))
    }

    func testFormatting() {
        XCTAssertEqual(Calculator.format(0.1 + 0.2), "0.3")
        XCTAssertEqual(Calculator.format(42), "42")
        XCTAssertEqual(Calculator.format(-1.5), "-1.5")
        XCTAssertEqual(Calculator.evaluate("10 / 3")?.formatted, "3.3333333333")
    }
}

@MainActor
final class UnitConverterTests: XCTestCase {
    func testLength() throws {
        let c = try XCTUnwrap(Calculator.evaluate("10 km to mi"))
        XCTAssertEqual(c.value, 6.213711922, accuracy: 1e-6)
        XCTAssertEqual(c.kind, .conversion(from: "km", to: "mi"))
    }

    func testTemperature() throws {
        XCTAssertEqual(try XCTUnwrap(Calculator.evaluate("212 f to c")).value, 100, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(Calculator.evaluate("0 c in k")).value, 273.15, accuracy: 1e-9)
    }

    func testAmbiguousInch() throws {
        let c = try XCTUnwrap(Calculator.evaluate("12 in to cm"))
        XCTAssertEqual(c.value, 30.48, accuracy: 1e-9)
    }

    func testDataAndVolume() throws {
        XCTAssertEqual(try XCTUnwrap(Calculator.evaluate("1 gib in mib")).value, 1024, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(Calculator.evaluate("1 gal to l")).value, 3.785411784, accuracy: 1e-9)
    }

    func testIncompatibleUnits() {
        XCTAssertNil(UnitConverter.convert("10 kg to km"))
        XCTAssertNil(UnitConverter.convert("open in finder"))
    }
}

@MainActor
final class FrecencyTests: XCTestCase {
    func testRecentAndFrequentRankHigher() {
        var store = FrecencyStore()
        let now = Date()
        store.record("a", at: now.addingTimeInterval(-30 * 86_400))
        store.record("b", at: now)
        store.record("c", at: now)
        store.record("c", at: now)
        XCTAssertEqual(store.topIDs(limit: 3, now: now), ["c", "b", "a"])
        XCTAssertEqual(store.score(for: "missing", now: now), 0)
    }
}

@MainActor
final class ClipboardHistoryTests: XCTestCase {
    func testDeduplicatesAndOrders() {
        var history = ClipboardHistory(limit: 10)
        history.add("one")
        history.add("two")
        history.add("one")
        XCTAssertEqual(history.entries.map(\.text), ["one", "two"])
    }

    func testIgnoresWhitespace() {
        var history = ClipboardHistory()
        XCTAssertFalse(history.add("   \n"))
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testLimitKeepsPinned() {
        var history = ClipboardHistory(limit: 2)
        history.add("pinned")
        history.togglePin(id: history.entries[0].id)
        history.add("a")
        history.add("b")
        history.add("c")
        XCTAssertEqual(Set(history.entries.map(\.text)), ["pinned", "b", "c"])
        XCTAssertEqual(history.search("").first?.text, "pinned")
    }

    func testSearch() {
        var history = ClipboardHistory()
        history.add("Hello World")
        history.add("foo")
        XCTAssertEqual(history.search("world").map(\.text), ["Hello World"])
    }

    func testClearKeepsPinned() {
        var history = ClipboardHistory()
        history.add("x")
        history.add("y")
        history.togglePin(id: history.entries[0].id)
        history.clear()
        XCTAssertEqual(history.entries.map(\.text), ["y"])
    }
}

@MainActor
final class PlaceholderTests: XCTestCase {
    private var context: PlaceholderContext {
        PlaceholderContext(date: Date(timeIntervalSince1970: 0), clipboard: "CLIP",
                           timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_US_POSIX"))
    }

    func testDateFormatAndClipboard() {
        let result = PlaceholderExpander.expand("{date:yyyy-MM-dd} {clipboard}", context: context)
        XCTAssertEqual(result.text, "1970-01-01 CLIP")
        XCTAssertNil(result.cursorOffsetFromEnd)
    }

    func testCursor() {
        let result = PlaceholderExpander.expand("Hi {cursor}!", context: context)
        XCTAssertEqual(result.text, "Hi !")
        XCTAssertEqual(result.cursorOffsetFromEnd, 1)
    }

    func testUnknownPlaceholderIsLeftAlone() {
        XCTAssertEqual(PlaceholderExpander.expand("{nope} {", context: context).text, "{nope} {")
    }

    func testKeywordBuffer() {
        var buffer = KeywordBuffer(maxLength: 8)
        XCTAssertNil(buffer.append(";s", keywords: [";sig", ";shrug"]))
        XCTAssertEqual(buffer.append("ig", keywords: [";sig", ";shrug"]), ";sig")
        XCTAssertEqual(buffer.buffer, "")
        _ = buffer.append(";sx", keywords: [";sig"])
        buffer.deleteBackward()
        XCTAssertEqual(buffer.append("ig", keywords: [";sig"]), ";sig")
    }
}

@MainActor
final class QuickLinkTests: XCTestCase {
    func testURLEncoding() {
        let link = QuickLink(name: "G", keyword: "g", urlTemplate: "https://example.com/?q={query}")
        XCTAssertEqual(link.url(for: "a&b c")?.absoluteString, "https://example.com/?q=a%26b%20c")
        XCTAssertEqual(link.argument(fromInput: "G swift ui"), "swift ui")
        XCTAssertNil(link.argument(fromInput: "github"))
    }

    func testURLDetection() {
        XCTAssertEqual(URLDetector.url(from: "apple.com")?.absoluteString, "https://apple.com")
        XCTAssertEqual(URLDetector.url(from: "https://x.dev/a?b=1")?.absoluteString, "https://x.dev/a?b=1")
        XCTAssertNil(URLDetector.url(from: "main.swift"))
        XCTAssertNil(URLDetector.url(from: "1.5"))
        XCTAssertNil(URLDetector.url(from: "hello world.com"))
    }
}

@MainActor
final class ScriptCommandTests: XCTestCase {
    func testParsesMetadata() throws {
        let script = """
        #!/usr/bin/env python3
        # @xcast.schemaVersion 1
        # @xcast.title Convert Thing
        # @xcast.mode fullOutput
        # @raycast.icon 🐍
        # @xcast.argument2 Second
        # @xcast.argument1 { "type": "text", "placeholder": "First", "optional": true }
        print("hi")
        """
        let cmd = try XCTUnwrap(ScriptCommandParser.parse(contents: script, path: "/tmp/x.py"))
        XCTAssertEqual(cmd.title, "Convert Thing")
        XCTAssertEqual(cmd.mode, .fullOutput)
        XCTAssertEqual(cmd.icon, "🐍")
        XCTAssertEqual(cmd.arguments.map(\.placeholder), ["First", "Second"])
        XCTAssertEqual(cmd.arguments.first?.isOptional, true)
        XCTAssertEqual(cmd.interpreter, ["/usr/bin/env", "python3"])
        XCTAssertEqual(ScriptCommandParser.commandLine(for: cmd, isExecutable: false, arguments: ["a"]),
                       ["/usr/bin/env", "python3", "/tmp/x.py", "a"])
    }

    func testRequiresTitle() {
        XCTAssertNil(ScriptCommandParser.parse(contents: "echo hi", path: "/tmp/a.sh"))
        XCTAssertNil(ScriptCommandParser.parse(contents: "echo '@xcast.title not a comment'", path: "/tmp/a.sh"))
    }

    func testSampleScriptParses() {
        XCTAssertEqual(ScriptCommandParser.parse(contents: ScriptCommandParser.sampleScript, path: "/s.sh")?.title, "Say Hello")
    }

    func testLastLine() {
        XCTAssertEqual(ScriptCommandParser.lastLine(of: "a\nb\n\n"), "b")
    }
}

@MainActor
final class WindowLayoutTests: XCTestCase {
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let window = CGRect(x: 100, y: 100, width: 600, height: 400)

    func testHalves() {
        XCTAssertEqual(WindowPosition.leftHalf.frame(in: screen, current: window), CGRect(x: 0, y: 25, width: 720, height: 875))
        XCTAssertEqual(WindowPosition.rightHalf.frame(in: screen, current: window), CGRect(x: 720, y: 25, width: 720, height: 875))
        XCTAssertEqual(WindowPosition.bottomHalf.frame(in: screen, current: window).maxY, screen.maxY)
    }

    func testCenterKeepsSize() {
        let f = WindowPosition.center.frame(in: screen, current: window)
        XCTAssertEqual(f.size, window.size)
        XCTAssertEqual(f.midX, screen.midX, accuracy: 1)
    }

    func testMoveBetweenScreens() {
        let other = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let moved = WindowPosition.move(window, from: screen, to: other)
        XCTAssertTrue(other.contains(moved))
    }
}

@MainActor
final class EmojiTests: XCTestCase {
    func testCatalogAndSearch() {
        XCTAssertGreaterThan(EmojiCatalog.all.count, 500)
        XCTAssertTrue(EmojiCatalog.search("grinning").contains { $0.character == "😀" })
    }
}
