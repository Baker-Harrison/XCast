import AppKit
import Carbon.HIToolbox
import Testing
import XCastKit
@testable import CaptureKit

@MainActor
@Suite struct CaptureModuleTests {
    private func solidImage(width: Int = 64, height: Int = 48) -> CGImage {
        let ctx = makeContext(width: width, height: height)!
        ctx.setFillColor(NSColor.systemBlue.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    @Test func settingsDefaultsAndClamping() {
        var settings = CaptureSettings()
        #expect(settings.saveToDisk)
        #expect(settings.showQuickAccess)
        #expect(settings.imageFormat == .png)
        #expect(settings.clampedRecFPS == 60)
        #expect(settings.clampedGifFPS == 15)
        #expect(settings.clampedGifMaxWidth == 960)
        #expect(settings.clampedTimerSeconds == 5)

        settings.recFPS = 1
        settings.gifFPS = 1
        settings.gifMaxWidth = 50
        settings.timerSeconds = 0
        #expect(settings.clampedRecFPS == 10)
        #expect(settings.clampedGifFPS == 5)
        #expect(settings.clampedGifMaxWidth == 200)
        #expect(settings.clampedTimerSeconds == 1)
    }

    @Test func settingsMigratesLegacyFlatKeys() {
        let context = ModuleContext.sandboxed("capture-migration")
        context.preferences.set(false, forKey: "capture.saveToDisk")
        context.preferences.set("jpg", forKey: "capture.imageFormat")
        context.preferences.set(10, forKey: "capture.timerSeconds")
        context.preferences.set("Snap", forKey: "capture.filePrefix")
        context.preferences.set("right", forKey: "capture.qaPosition")

        let services = CaptureServices(context: context)
        #expect(!services.config.saveToDisk)
        #expect(services.config.imageFormat == .jpg)
        #expect(services.config.timerSeconds == 10)
        #expect(services.config.filePrefix == "Snap")
        #expect(services.config.qaPosition == .right)
    }

    @Test func hotkeyManagerStoresClearsAndResetsBindings() {
        let store = PreferenceStore.isolated(named: "capture-hk-\(UUID().uuidString)")
        let manager = HotkeyManager(preferences: store, useSystemShortcuts: { true })
        let custom = HotKeyCombo(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: UInt32(cmdKey | optionKey))

        manager.set(custom, for: .ocr)
        #expect(manager.hotkey(for: .ocr) == custom)

        manager.set(nil, for: .ocr)
        #expect(manager.hotkey(for: .ocr) == nil)

        manager.reset(.ocr)
        #expect(manager.hotkey(for: .ocr) == HotkeyAction.ocr.defaultHotkey(useSystemShortcuts: true))
    }

    @Test func historyAddsPersistsReplacesAndDeletesItems() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("capture-hist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let history = History(directory: dir, historyDays: { 30 })
        let item = history.add(image: solidImage(width: 80, height: 60), scale: 2, format: .png)
        history.flushWrites()

        #expect(history.items.count == 1)
        #expect(history.item(id: item.id)?.width == 80)
        #expect(FileManager.default.fileExists(atPath: history.url(item).path))

        history.replaceImage(item, with: solidImage(width: 120, height: 90))
        #expect(history.item(id: item.id)?.width == 120)

        let reloaded = History(directory: dir, historyDays: { 30 })
        #expect(reloaded.items.count == 1)
        #expect(reloaded.items.first?.id == item.id)

        history.delete(item)
        #expect(history.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: history.url(item).path))
    }

    @Test func deliverWritesToConfiguredDirectoryAndHistory() {
        let context = ModuleContext.sandboxed("capture-deliver")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        let saveDir = context.supportDirectory(named: "Saved")
        let services = CaptureServices(context: context)
        services.settings.update {
            $0.saveToDisk = true
            $0.saveDirectory = saveDir.path
            $0.showQuickAccess = false
            $0.openAnnotator = false
            $0.copyToClipboard = false
            $0.playSounds = false
            $0.filePrefix = "TestShot"
        }

        services.coordinator.deliver(solidImage(width: 100, height: 50), scale: 2)
        services.history.flushWrites()

        #expect(services.history.items.count == 1)
        let savedPath = services.history.items.first?.savedPath
        #expect(savedPath != nil)
        if let savedPath {
            #expect(savedPath.hasPrefix(saveDir.path))
            #expect(FileManager.default.fileExists(atPath: savedPath))
        }
    }

    @Test func moduleCommandsAndTimerQueryUseInjectedContext() {
        let context = ModuleContext.sandboxed("capture-module")
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        let module = CaptureModule(context: context)

        let commands = module.commands()
        #expect(commands.contains { $0.id == HotkeyAction.captureArea.rawValue })
        #expect(commands.contains { $0.id == "search" })
        #expect(commands.contains { $0.id == "settings" })

        if let settingsCommand = commands.first(where: { $0.id == "settings" }),
           case .run(let run) = settingsCommand.action {
            _ = run()
            #expect(context.detachedHost?.openedSettings == ["capture"])
        } else {
            Issue.record("Missing settings command")
        }

        let timerResults = module.results(for: "timer 7")
        #expect(timerResults.count == 1)
        #expect(timerResults.first?.id == "timer-7")
        #expect(module.settingsView() != nil)
        #expect(module.permissions.contains { $0.permission == .screenRecording && $0.required })
    }

    @Test func captureGuardsMissingScreenRecordingPermission() {
        let context = ModuleContext.sandboxed("capture-perms", granting: [])
        defer { try? FileManager.default.removeItem(at: context.supportDirectory) }
        let services = CaptureServices(context: context)

        services.coordinator.captureArea()
        #expect(context.detachedHost?.requestedPermissions == [.screenRecording])
    }
}
