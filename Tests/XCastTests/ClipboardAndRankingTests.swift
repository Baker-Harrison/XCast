import AppKit
import Testing
import XCastCore
import XCastKit
@testable import XCast

struct ClipboardAndRankingTests {
    @Test func searchPreservesKindsOrderAndMetadata() async throws {
        let index = ClipboardSearchIndex()
        var history = ClipboardHistory()
        history.addImage(fileName: "example.png", summary: "Image 10×10")
        history.add("Image 10×10")
        history.add("Café\nSecond", sourceApp: "Editor")
        let pinned = try #require(history.entries.last)
        history.togglePin(id: pinned.id)
        for query in ["", "image", "CAFE", "editor", "unmatched"] {
            let matches = try await index.matches(in: history, query: query)
            #expect(matches.map(\.entry) == history.search(query))
        }
        let results = try await index.matches(in: history, query: "Image")
        #expect(results.map(\.entry.isImage) == [true, false])
        history.clear()
        let remaining = try await index.matches(in: history, query: "")
        #expect(remaining.map(\.entry.id) == [pinned.id])
    }

    @MainActor @Test func rankingResetAndOptOutSurviveRelaunch() {
        let context = ModuleContext.sandboxed("ranking-reset")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        let files = JSONFileStore(directory: context.supportDirectory)
        let settings = AppSettings(defaults: context.preferences)
        let recorder = UsageRecorder(settings: settings, files: files, previousApp: { nil })
        recorder.record("open-url", query: "https://example.org/fixture")
        #expect(recorder.history.events.first?.query == "")
        #expect(recorder.score(for: "open-url") > 0)
        settings.personalizedRankingEnabled = false
        #expect(recorder.score(for: "open-url") == 0)
        recorder.clearLearnedData()
        recorder.record("test", query: "fixture")
        files.flushPendingWrites()
        settings.personalizedRankingEnabled = true
        let loaded = UsageRecorder(settings: settings, files: files, previousApp: { nil })
        #expect(loaded.history.events.isEmpty)
        #expect(loaded.frecency.entries.isEmpty)
    }

    @MainActor @Test func switchingAwayFromIgnoredAppDiscardsAmbiguousCopy() {
        let context = ModuleContext.sandboxed("ignored-copy")
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let settings = AppSettings(defaults: context.preferences)
        settings.clipboardIgnoredApps = "Ignored"
        let monitor = ClipboardMonitor(settings: settings, files: JSONFileStore(directory: context.supportDirectory),
                                       pasteboard: pb, sourceApp: { "Allowed" })
        monitor.sourceChanged(to: "Ignored")
        pb.clearContents()
        pb.setString("fixture", forType: .string)
        monitor.sourceChanged(to: "Allowed")
        monitor.poll()
        #expect(monitor.history.entries.isEmpty)
    }

    @MainActor @Test func clearingDuringConversionRemovesTheImageAndItsFile() async throws {
        let context = ModuleContext.sandboxed("clear-copy")
        let pb = NSPasteboard.withUniqueName()
        let files = JSONFileStore(directory: context.supportDirectory)
        defer {
            pb.releaseGlobally()
            files.flushPendingWrites()
            try? FileManager.default.removeItem(at: context.supportDirectory)
        }
        let monitor = ClipboardMonitor(settings: AppSettings(defaults: context.preferences), files: files,
                                       pasteboard: pb, sourceApp: { "Editor" })
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                   bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        pb.clearContents()
        pb.setData(png, forType: .png)
        monitor.poll()
        monitor.clear()
        await monitor.finishImageWork()
        #expect(monitor.history.entries.isEmpty)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: files.url(for: "clipboard-images").path)
        #expect(remaining.isEmpty)
    }

    @Test func expiryDoesNotRequireAnotherSearch() {
        var history = UsageHistory()
        let now = Date()
        history.record("old", query: "fixture", context: UsageContext(now: now))
        let expired = history.expireQueries(now: now.addingTimeInterval(UsageHistory.queryRetention + 1))
        #expect(expired)
        #expect(history.events.first?.query == "")
    }
}
