import AppKit
import Combine
import XCastCore
import XCastKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let environment = AppEnvironment.shared
    private var launcher: LauncherWindowController!
    private var settingsWindow: SettingsWindowController!
    private let menuBar = MenuBarController()
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        environment.bootstrap()
        environment.modules.startEnabled()
        launcher = LauncherWindowController(environment: environment)
        settingsWindow = SettingsWindowController(environment: environment)
        environment.openSettings = { [weak self] tab in self?.settingsWindow.show(tab: tab) }
        XCastHost.openSettings = { [weak self] id in
            self?.launcher.hide()
            self?.settingsWindow.show(tab: id.map { .module($0) } ?? .general)
        }
        XCastHost.openPermissions = { [weak self] in
            self?.launcher.hide()
            self?.settingsWindow.show(tab: .permissions)
        }
        XCastHost.showHUD = { message, symbol in HUD.show(message, symbol: symbol) }
        XCastHost.showLauncher = { [weak self] in self?.launcher.show() }
        XCastHost.setMenuBarStatus = { [weak self] id, status in
            if Thread.isMainThread {
                self?.menuBar.set(status, for: id)
            } else {
                DispatchQueue.main.async { self?.menuBar.set(status, for: id) }
            }
        }
        XCastHost.requestPermission = { [weak self] permission, moduleName in
            MainActor.assumeIsolated {
                if permission.status == .notDetermined {
                    permission.request()
                } else {
                    HUD.show("\(moduleName) needs \(permission.title). Turn XCast on in System Settings.", symbol: permission.symbol)
                    self?.settingsWindow.show(tab: .permissions)
                }
            }
        }
        menuBar.populate = { [weak self] menu in self?.fillStatusMenu(menu) }
        XCastHost.isMenuBarStatusVisible = { [weak self] id in self?.menuBar.visibleStatusID == id }
        XCastHost.previousApp = { [weak self] in
            self?.launcher.previousApp ?? NSWorkspace.shared.frontmostApplication
        }

        buildMainMenu()
        registerHotKey()

        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyChanged),
                                               name: .xcastHotKeyChanged, object: nil)

        environment.settings.$showMenuBarIcon
            .removeDuplicates()
            .sink { [weak self] show in self?.menuBar.setUserWantsIcon(show) }
            .store(in: &cancellables)

        // First launch: show the launcher so people know it's running.
        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.launcher.show()
                HUD.show("XCast is running – press \(self?.environment.settings.launcherHotKey.displayString ?? "⌥Space")",
                         symbol: "command")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Modules release what they hold: Keep Awake ends its session and restores lid-close sleep.
        environment.modules.stopAll()
        JSONFileStore.flushPendingWrites()
    }

    /// Re-opening the app from Finder/Dock shows the launcher.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        launcher.show()
        return true
    }

    // MARK: - Hotkey

    @objc private func hotKeyChanged() {
        registerHotKey()
    }

    private func registerHotKey() {
        hotKey = nil
        let combo = environment.settings.launcherHotKey
        hotKey = HotKey(combo: combo) { [weak self] in
            self?.launcher.toggle()
        }
        if hotKey == nil {
            NSLog("XCast: could not register hotkey \(combo.displayString); it may be in use by another app.")
        }
    }

    // MARK: - Menus

    /// XCast's menu bar menu, rebuilt each time it opens.
    private func fillStatusMenu(_ menu: NSMenu) {
        let combo = environment.settings.launcherHotKey.displayString
        let open = NSMenuItem(title: "Open XCast", action: #selector(openLauncher), keyEquivalent: "")
        open.target = self
        open.image = NSImage(systemSymbolName: "command", accessibilityDescription: nil)
        open.toolTip = combo
        menu.addItem(open)
        let clipboard = NSMenuItem(title: "Clipboard History", action: #selector(openClipboardHistory), keyEquivalent: "")
        clipboard.target = self
        clipboard.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        menu.addItem(clipboard)
        let moduleItems = environment.modules.menuItems()
        if !moduleItems.isEmpty {
            menu.addItem(.separator())
            moduleItems.forEach(menu.addItem)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit XCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// Standard app + Edit menus so ⌘C/⌘V/⌘Q work in the settings window.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide XCast", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: "Quit XCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }

    @objc private func openLauncher() {
        launcher.show()
    }

    @objc private func openClipboardHistory() {
        launcher.show()
        launcher.viewModel.push(ClipboardScreen(environment: environment))
    }

    @objc private func openSettings() {
        launcher.hide()
        settingsWindow.show()
    }
}
