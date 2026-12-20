import AppKit
import Testing
import XCastKit
@testable import CaptureKit

@MainActor
@Suite(.serialized) struct EditorAutoSaveTests {
    private func solidImage(width: Int = 120, height: Int = 80, color: NSColor = .systemBlue) -> CGImage {
        let ctx = makeContext(width: width, height: height)!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func makeServices(_ name: String) -> (ModuleContext, CaptureServices, URL) {
        let context = ModuleContext.sandboxed(name)
        let saveDir = context.supportDirectory(named: "Saved")
        let services = CaptureServices(context: context)
        services.settings.update {
            $0.saveDirectory = saveDir.path
            $0.playSounds = false
        }
        return (context, services, saveDir)
    }

    @Test func missingMovieNeverEntersHistory() {
        let (context, services, _) = makeServices("missing-movie")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        #expect(throws: (any Error).self) {
            try services.history.add(movie: context.supportDirectory.appendingPathComponent("missing.mov"), kind: .video, size: .zero)
        }
        #expect(services.history.items.isEmpty)
    }

    @Test func failedSaveKeepsEditsDirtyForRetry() async throws {
        let (context, services, directory) = makeServices("editor-retry")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        try Data([1]).write(to: directory)
        let target = directory.appendingPathComponent("test.png")
        let session = EditorSession(services: services, image: solidImage(), item: nil, fileURL: target)
        session.canvas.state.crop = CGRect(x: 0, y: 0, width: 50, height: 40)
        session.save()
        await session.waitForSave()
        #expect(session.model.saveFailed)
        #expect(session.canvas.dirty)
        #expect(try Data(contentsOf: directory) == Data([1]))
        try FileManager.default.removeItem(at: directory)
        session.save()
        await session.waitForSave()
        #expect(!session.canvas.dirty)
        #expect(ImageExport.load(target)?.width == 50)
    }

    @Test func defaultsEnableAutoSaveAndCopy() {
        let settings = CaptureSettings()
        #expect(settings.saveToDisk)
        #expect(settings.copyToClipboard)
    }

    @Test func openingUnsavedItemSavesToDiskAndCopiesToClipboard() async {
        let (context, services, saveDir) = makeServices("editor-open-unsaved")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let image = solidImage(width: 96, height: 64)
        let item = services.history.add(image: image, scale: 2, format: .png)
        services.history.flushWrites()

        let session = EditorSession(services: services, image: image, item: item, fileURL: nil)
        services.history.flushWrites()
        await session.waitForSave()

        let savedPath = session.item?.savedPath
        #expect(savedPath != nil)
        if let savedPath {
            #expect(savedPath.hasPrefix(saveDir.path))
            #expect(FileManager.default.fileExists(atPath: savedPath))
        }
        let pasted = services.clipboard.image()
        #expect(pasted?.width == 96)
        #expect(pasted?.height == 64)
        #expect(!session.canvas.dirty)
    }

    @Test func footerHintsOmitManualSaveAndCopy() async {
        let (context, services, _) = makeServices("editor-footer-hints")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let session = EditorSession(services: services, image: solidImage(), item: nil, fileURL: nil)
        let labels = session.hosted.footerHints.map(\.label)
        #expect(!labels.contains("Save"))
        #expect(!labels.contains("Copy"))
        #expect(labels.contains("Pin"))
        #expect(labels.contains("Undo"))
    }

    @Test func markupAutoSavesCopiesAndNeverPromptsToDiscardOnEscape() async {
        let (context, services, saveDir) = makeServices("editor-autosave-markup")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let image = solidImage(width: 120, height: 80)
        let saveURL = services.coordinator.reserveSaveURL(ext: "png")
        let item = services.history.add(image: image, scale: 2, format: .png, saveTo: saveURL) { _ in
            services.coordinator.releaseSaveURL(saveURL)
        }
        services.history.flushWrites()

        let session = EditorSession(services: services, image: image, item: item, fileURL: nil)
        session.canvas.pendingCrop = CGRect(x: 10, y: 10, width: 60, height: 40)
        session.canvas.applyCrop()
        services.history.flushWrites()
        await session.waitForSave()

        #expect(!session.canvas.dirty)
        #expect(session.respondToEscape() == .exit)
        #expect(services.history.item(id: item.id)?.width == 60)
        #expect(services.history.item(id: item.id)?.height == 40)
        let saved = ImageExport.load(saveURL)
        #expect(saved?.width == 60)
        #expect(saved?.height == 40)
        #expect(saveURL.path.hasPrefix(saveDir.path))
        let pasted = services.clipboard.image()
        #expect(pasted?.width == 60)
        #expect(pasted?.height == 40)

        session.canvas.undo()
        services.history.flushWrites()
        await session.waitForSave()

        #expect(!session.canvas.dirty)
        #expect(ImageExport.load(saveURL)?.width == 120)
        #expect(services.clipboard.image()?.width == 120)
    }

    @Test func editingStandaloneFileAutoSavesInPlaceAndCopies() async throws {
        let (context, services, _) = makeServices("editor-file-autosave")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let fileURL = context.supportDirectory.appendingPathComponent("standalone.png")
        let image = solidImage(width: 100, height: 80)
        try ImageExport.write(image, to: fileURL, format: .png)

        let session = EditorSession(services: services, image: image, item: nil, fileURL: fileURL)
        session.canvas.pendingCrop = CGRect(x: 0, y: 0, width: 50, height: 40)
        session.canvas.applyCrop()
        services.history.flushWrites()
        await session.waitForSave()

        #expect(!session.canvas.dirty)
        #expect(ImageExport.load(fileURL)?.width == 50)
        #expect(ImageExport.load(fileURL)?.height == 40)
        #expect(services.clipboard.image()?.width == 50)
        #expect(session.respondToEscape() == .exit)
    }

    @Test func escapeCommitsTextAutoSavesAndThenExitsCleanly() async {
        let (context, services, _) = makeServices("editor-text-escape")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let session = EditorSession(services: services, image: solidImage(), item: nil, fileURL: nil)
        session.canvas.beginText(at: CGPoint(x: 20, y: 20), editing: nil)
        session.canvas.textField?.stringValue = "Note"

        #expect(session.respondToEscape() == .consumed)
        #expect(!session.canvas.isEditingText)
        #expect(session.canvas.dirty)
        #expect(session.item != nil)
        services.history.flushWrites()
        await session.waitForSave()
        #expect(!session.canvas.dirty)
        if let savedPath = session.item?.savedPath {
            #expect(FileManager.default.fileExists(atPath: savedPath))
        } else {
            Issue.record("Expected auto-saved file path")
        }

        #expect(session.respondToEscape() == .exit)
    }

    @Test func doneCommitsPendingEditsAndDismissesEditor() async {
        let (context, services, _) = makeServices("editor-done-button")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }

        let session = EditorSession(services: services, image: solidImage(), item: nil, fileURL: nil)
        session.canvas.state.crop = CGRect(x: 0, y: 0, width: 60, height: 40)
        #expect(session.canvas.dirty)

        session.done()
        services.history.flushWrites()
        await session.waitForSave()

        #expect(!session.canvas.dirty)
        #expect(session.item != nil)
        #expect(context.detachedHost?.dismissedEditors.contains { $0 === session.hosted } == true)
    }
}
