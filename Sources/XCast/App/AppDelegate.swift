import AppKit
import Combine
import Darwin
import UserNotifications
import XCastCore
import XCastKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, XCastHosting {
    private lazy var environment = AppEnvironment(host: self)
    private var launcher: LauncherWindowController!
    private var settingsWindow: SettingsWindowController!
    private let menuBar = MenuBarController()
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()
    private var memoryPressure: DispatchSourceMemoryPressure?

    func applicationDidFinishLaunching(_ notification: Notification) {
        environment.bootstrap()
        launcher = LauncherWindowController(environment: environment)
        settingsWindow = SettingsWindowController(environment: environment)
        environment.openSettings = { [weak self] tab, itemID in self?.settingsWindow.show(tab: tab, selecting: itemID) }
        environment.setHotKeyPaused = { [weak self] paused in
            if paused { self?.hotKey = nil } else { self?.registerHotKey() }
        }
        menuBar.populate = { [weak self] menu in self?.fillStatusMenu(menu) }
        environment.modules.startEnabled(staggered: true)
        MainThread.after(2.0) { malloc_zone_pressure_relief(nil, 0) }

        buildMainMenu()
        registerHotKey()
        watchMemoryPressure()

        environment.settings.$launcherHotKey.dropFirst()
            .sink { [weak self] combo in self?.registerHotKey(combo) }
            .store(in: &cancellables)
        environment.settings.$showMenuBarIcon.removeDuplicates()
            .sink { [weak self] show in self?.menuBar.setUserWantsIcon(show) }
            .store(in: &cancellables)

        if !PreferenceStore.standard.bool(forKey: "hasLaunchedBefore") {
            PreferenceStore.standard.set(true, forKey: "hasLaunchedBefore")
            MainThread.after(0.4) { [weak self] in
                self?.launcher.show()
            }
        }
    }

    func openSettings(_ moduleID: String?) {
        launcher.hide()
        settingsWindow.show(tab: moduleID.map { .module($0) } ?? .general)
    }

    func openPermissions() {
        launcher.hide()
        settingsWindow.show(tab: .permissions)
    }

    func showHUD(_ message: String, symbol: String) { HUD.show(message, symbol: symbol) }
    func showLauncher() { launcher.show() }
    func openWorkspace(_ moduleID: String) { launcher.openWorkspace(moduleID) }
    func presentEditor(_ editor: HostedEditor) { launcher.present(editor) }
    func dismissEditor(_ editor: HostedEditor) { launcher.dismiss(editor) }
    func previousApp() -> NSRunningApplication? { launcher.previousApp ?? NSWorkspace.shared.frontmostApplication }
    func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String) { menuBar.set(status, for: moduleID) }
    func isMenuBarStatusVisible(_ moduleID: String) -> Bool { menuBar.visibleStatusID == moduleID }

    func requestPermission(_ permission: Permission, for moduleName: String) {
        if environment.permissions.status(of: permission) == .notDetermined {
            environment.permissions.request(permission)
        } else {
            HUD.show("\(moduleName) needs \(permission.title). Turn XCast on in System Settings.", symbol: permission.symbol)
            settingsWindow.show(tab: .permissions)
        }
    }

    func postNotification(title: String, body: String, identifier: String?) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier ?? UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.modules.stopAll()
        environment.files.flushPendingWrites()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        launcher.show()
        return true
    }

    private func watchMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                IconCache.purge()
                FilePreviewCache.purge()
                self?.environment.modules.releaseMemory()
                malloc_zone_pressure_relief(nil, 0)
            }
        }
        source.resume()
        memoryPressure = source
    }

    func refreshLauncherSearch() {
        guard let launcher, launcher.isVisible else { return }
        let model = launcher.viewModel
        guard model.isAtRoot, !model.query.isEmpty else { return }
        model.reload(resetSelection: false)
    }

    private func registerHotKey(_ updated: HotKeyCombo? = nil) {
        hotKey = nil
        let combo = updated ?? environment.settings.launcherHotKey
        hotKey = HotKey(combo: combo) { [weak self] in self?.launcher.toggle() }
        environment.settings.shortcutUnavailable = hotKey == nil
        if hotKey == nil {
            NSLog("XCast: could not register hotkey \(combo.displayString); it may be in use by another app.")
        }
    }

    private func fillStatusMenu(_ menu: NSMenu) {
        let open = NSMenuItem(title: "Open XCast", action: #selector(openLauncher), keyEquivalent: "")
        open.target = self
        open.image = NSImage(systemSymbolName: "command", accessibilityDescription: nil)
        open.toolTip = environment.settings.launcherHotKey.displayString
        menu.addItem(open)
        menu.addItem(.separator())
        let tools = NSMenu()
        for ws in WorkspaceDescriptor.all where ws.id == "clipboard" || environment.modules.module(withID: ws.id) != nil {
            let item = NSMenuItem(title: ws.menuTitle, action: #selector(openWorkspaceFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ws.id
            item.image = NSImage(systemSymbolName: ws.menuSymbol, accessibilityDescription: nil)
            tools.addItem(item)
        }
        let directory = NSMenuItem(title: "Tools", action: nil, keyEquivalent: "")
        directory.submenu = tools
        directory.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        menu.addItem(directory)
        let moduleItems = environment.modules.menuItems()
        if !moduleItems.isEmpty {
            menu.addItem(.separator())
            moduleItems.forEach(menu.addItem)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit XCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func buildMainMenu() {
        let main = NSMenu()
        func addMenu(_ title: String?, _ items: [NSMenuItem]) {
            let item = NSMenuItem()
            let menu = title.map { NSMenu(title: $0) } ?? NSMenu()
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
        }
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settings.target = self
        addMenu(nil, [
            settings, .separator(),
            NSMenuItem(title: "Hide XCast", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: "Quit XCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        ])
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        addMenu("Edit", [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"), redo, .separator(),
            NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        ])
        addMenu("Window", [
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        ])
        NSApp.mainMenu = main
    }

    @objc private func openLauncher() { launcher.show() }
    @objc private func openWorkspaceFromMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { launcher.openWorkspace(id) }
    }
    @objc private func openSettingsWindow() { launcher.hide(); settingsWindow.show() }
}
