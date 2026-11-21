import Foundation
import Testing
import XCastKit
@testable import WindowsKit

@MainActor
struct WindowsSettingsTests {
    private func store(_ context: ModuleContext, legacy: PreferenceStore? = nil) -> Store {
        Store(preferences: context.preferences, legacy: { legacy })
    }

    @Test func freshInstallsGetTheDefaultCommands() {
        let settings = store(.sandboxed("windows-fresh")).value
        #expect(settings.horizontalCommands.first?.key == "left")
        #expect(settings.snapWindows)
        #expect(settings.padding == 8)
    }

    @Test func perKeySettingsFromEarlierVersionsAreCarriedOver() throws {
        let context = ModuleContext.sandboxed("windows-perkey")
        context.preferences.set(false, forKey: "windows.snapWindows")
        context.preferences.set(14.0, forKey: "windows.padding")
        context.preferences.set("Compact", forKey: "windows.greenButtonAppearance")
        context.preferences.set(["com.apple.Terminal"], forKey: "windows.ignoredApps")
        context.preferences.set(true, forKey: "windows.preferencesSync")
        let custom = [Command(custom: "Mine")]
        context.preferences.set(try JSONEncoder().encode(custom), forKey: "windows.verticalCommands")
        let settings = store(context).value
        #expect(!settings.snapWindows)
        #expect(settings.padding == 14)
        #expect(settings.greenButtonAppearance == .compact)
        #expect(settings.ignoredApps == ["com.apple.Terminal"])
        #expect(settings.syncsWithICloud)
        #expect(settings.verticalCommands.map(\.name) == ["Mine"])
        #expect(settings.horizontalCommands.first?.key == "left")
    }

    @Test func theOriginalAppsSettingsAreImportedWhenNothingNewerExists() {
        let legacy = PreferenceStore.isolated(named: "windows.legacy.\(UUID().uuidString)")
        legacy.set(false, forKey: "showGreenButtonMenu")
        legacy.set(true, forKey: "launchAtLogin")
        let settings = store(.sandboxed("windows-legacy"), legacy: legacy).value
        #expect(!settings.showGreenButtonMenu)
    }

    @Test func newerSettingsWinOverTheOriginalApp() {
        let legacy = PreferenceStore.isolated(named: "windows.legacy.\(UUID().uuidString)")
        legacy.set(false, forKey: "snapWindows")
        let context = ModuleContext.sandboxed("windows-newer")
        context.preferences.set(true, forKey: "windows.snapWindows")
        #expect(store(context, legacy: legacy).value.snapWindows)
    }

    @Test func changesPersistAndMigrationRunsOnlyOnce() {
        let context = ModuleContext.sandboxed("windows-persist")
        context.preferences.set(false, forKey: "windows.snapWindows")
        let first = store(context)
        first.snapWindows = true
        context.preferences.set(false, forKey: "windows.snapWindows")
        #expect(store(context).snapWindows)
    }

    @Test func updatingACommandChangesBothOrientations() {
        let windows = store(.sandboxed("windows-update"))
        windows.update("left") { $0.shortcutEnabled = false }
        #expect(windows.command("left", axis: .horizontal)?.shortcutEnabled == false)
        #expect(windows.value.allCommands.filter { $0.key == "left" }.allSatisfy { !$0.shortcutEnabled })
    }

    @Test func hotKeysSkipDuplicatesDividersAndDisabledShortcuts() {
        let windows = store(.sandboxed("windows-hotkeys"))
        let before = windows.value.hotKeyShortcuts
        #expect(Set(before.map(\.displayString)).count == before.count)
        windows.update("left") { $0.shortcutEnabled = false }
        #expect(windows.value.hotKeyShortcuts.count == before.count - 1)
    }

    @Test func ignoringAnAppTogglesIt() {
        let windows = store(.sandboxed("windows-ignore"))
        windows.toggleIgnored("com.example.app")
        #expect(windows.isIgnored("com.example.app"))
        windows.toggleIgnored("com.example.app")
        #expect(!windows.isIgnored("com.example.app"))
        #expect(!windows.isIgnored(nil))
    }

    @Test func restoringPreferencesKeepsCommandsAndIgnoredApps() {
        let windows = store(.sandboxed("windows-reset"))
        windows.padding = 30
        windows.toggleIgnored("com.example.app")
        windows.update("left") { $0.name = "Renamed" }
        windows.resetPreferences()
        #expect(windows.padding == 8)
        #expect(windows.isIgnored("com.example.app"))
        #expect(windows.command("left", axis: .horizontal)?.name == "Renamed")
        windows.resetCommands()
        #expect(windows.command("left", axis: .horizontal)?.name == "Left")
    }

    @Test func iCloudCopiesKeepTheLocalSyncChoice() {
        var remote = WindowsSettings()
        remote.syncsWithICloud = false
        remote.padding = 3
        var local = WindowsSettings()
        local.syncsWithICloud = true
        let merged = remote.syncedCopy(keepingLocal: local)
        #expect(merged.syncsWithICloud)
        #expect(merged.padding == 3)
    }

    @Test func launcherShowsEachCommandOnceWithItsShortcut() throws {
        let windows = WindowsModule(context: .sandboxed("windows-launcher"))
        let titles = windows.commands().map(\.title)
        #expect(titles.filter { $0 == "Left Half" }.count == 1)
        let left = try #require(windows.commands().first { $0.title == "Left Half" })
        #expect(left.presentation.accessory != nil)
        #expect(left.extraActions.map(\.title).contains("Edit Commands and Shortcuts"))
    }

    @Test func snappingWithoutAccessibilityAsksForPermission() {
        let context = ModuleContext.sandboxed("windows-permission")
        let windows = WindowsModule(context: context)
        #expect(windows.runLayout(.almostMaximize) == SnapFailure.noPermission.message)
        #expect(context.detachedHost?.openedSettings == [nil])
    }

    @Test func toggleCommandsFlipTheirSetting() throws {
        let windows = WindowsModule(context: .sandboxed("windows-toggle"))
        let toggle = try #require(windows.commands().first { $0.id == "toggle-drag" })
        guard case .run(let run) = toggle.action else { return }
        #expect(run() == "Drag to snap is off")
        #expect(!windows.store.snapWindows)
    }
}
