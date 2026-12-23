import AppKit
import Carbon.HIToolbox
import Testing
import XCastKit
@testable import SwitcherKit

@MainActor
struct SwitcherModuleTests {
    private final class KeyLog { var changes: [(SymbolicHotKey, Bool)] = [] }

    private func commandTab() -> ShortcutConfig {
        var shortcut = ShortcutConfig()
        shortcut.holdModifiers = NSEvent.ModifierFlags.command.rawValue
        shortcut.nextKey = KeyCombo(keyCode: UInt16(kVK_Tab), modifiers: 0)
        return shortcut
    }

    @Test func missedTerminationDoesNotLeaveAWindowlessEntryAfterRelaunch() {
        let manager = SwitcherModule(context: .sandboxed("switcher-relaunch")).windows
        let app = manager.trackApp(.current)
        app.isRegular = true
        let shortcut = ShortcutConfig()
        manager.removeMissingApps(runningPids: [app.pid])
        #expect(manager.list(for: shortcut, screen: nil).map(\.id) == ["app-\(app.pid)"])

        manager.removeMissingApps(runningPids: [app.pid + 1])
        #expect(manager.list(for: shortcut, screen: nil).isEmpty)
        #expect(manager.apps[app.pid] == nil)
    }

    @Test func withoutAccessibilityTheLauncherExplainsWhatIsMissing() throws {
        let context = ModuleContext.sandboxed("switcher-no-ax")
        let switcher = SwitcherModule(context: context)
        let entry = try #require(switcher.commands().first)
        #expect(entry.subtitle == "Needs Accessibility access")
        guard case .list(_, _, let provider) = entry.action else { Issue.record("expected a list"); return }
        let grant = try #require(provider().first)
        #expect(grant.title == "Allow Accessibility Access")
        guard case .run(let run) = grant.action else { return }
        _ = run()
        #expect(context.detachedHost?.openedSettings == [nil])
    }

    @Test func showingTheSwitcherBeforeItStartsAsksForPermission() {
        let context = ModuleContext.sandboxed("switcher-show")
        SwitcherModule(context: context).showSwitcherSoon(after: 0)
        #expect(context.detachedHost?.openedSettings == [nil])
    }

    @Test func launcherSearchStaysQuietUntilTheCoreRuns() {
        #expect(SwitcherModule(context: .sandboxed("switcher-search")).results(for: "safari").isEmpty)
    }

    @Test func settingsChangesAreIgnoredBeforeTheCoreStarts() {
        let log = KeyLog()
        let keys = SystemSwitcherKeys(isEnabled: { _ in true }) { log.changes.append(($0, $1)) }
        let switcher = SwitcherModule(context: .sandboxed("switcher-apply"), systemKeys: keys)
        var new = SwitcherSettings()
        new.shortcuts = [commandTab()]
        switcher.apply(old: SwitcherSettings(), new: new)
        #expect(log.changes.isEmpty)
    }

    @Test func commandTabTakesOverTheSystemSwitcherAndGivesItBack() {
        let log = KeyLog()
        let keys = SystemSwitcherKeys(isEnabled: { _ in true }) { log.changes.append(($0, $1)) }
        keys.update(for: [commandTab()])
        #expect(keys.disabled == [.commandTab, .commandShiftTab])
        #expect(log.changes.allSatisfy { !$0.1 })
        keys.restoreAll()
        #expect(keys.disabled.isEmpty)
        #expect(log.changes.suffix(2).allSatisfy { $0.1 })
    }

    @Test func preservesPreviouslyDisabledKeys() {
        let log = KeyLog()
        let keys = SystemSwitcherKeys(isEnabled: { _ in false }) { log.changes.append(($0, $1)) }
        keys.update(for: [commandTab()])
        keys.restoreAll()
        #expect(log.changes.isEmpty)
    }

    @Test func settingsPersistThroughTheSharedStore() {
        let context = ModuleContext.sandboxed("switcher-persist")
        SwitcherModule(context: context).prefs.update { $0.hideAppBadges = true }
        #expect(SwitcherModule(context: context).prefs.value.hideAppBadges)
    }

    @Test func theSettingsHintNamesTheFirstActiveShortcut() {
        var settings = SwitcherSettings()
        settings.shortcuts = [ShortcutConfig(), commandTab()]
        settings.shortcuts[0].enabled = false
        #expect(settings.firstActiveShortcut?.nextKey.keyCode == UInt16(kVK_Tab))
    }

    @Test func tapsRouteKeysToTheSwitcherOnlyWhenTheGateAllows() {
        let switcher = SwitcherModule(context: .sandboxed("switcher-gate"))
        switcher.taps.gate.setTriggers([commandTab()])
        #expect(switcher.taps.gate.needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: .maskCommand))
        #expect(!switcher.taps.gate.needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: []))
        switcher.taps.paused = true
        #expect(!switcher.taps.gate.needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: .maskCommand))
    }

    @Test func stoppingBeforeStartingIsHarmless() {
        let switcher = SwitcherModule(context: .sandboxed("switcher-stop"))
        switcher.stop()
        #expect(!switcher.coreStarted)
    }
}
