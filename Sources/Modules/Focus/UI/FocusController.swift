import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class FocusController: NSObject, NSMenuDelegate, NSWindowDelegate {
    let model: FocusModel
    let host: XCastHosting
    let moduleID: String
    let statusMenu = NSMenu()
    var mainWindow: FocusWindow?
    var statsWindow: NSWindow?
    var floater: NSPanel?
    var hotKey: HotKey?
    var hotKeyPreset: HotkeyPreset?
    var cancellables = Set<AnyCancellable>()
    var flagsMonitor: Any?
    var workspaceObserver: NSObjectProtocol?
    var occlusionObserver: NSObjectProtocol?
    var floaterObserver: NSObjectProtocol?
    var promptOpen = false
    var tearingDown = false

    private lazy var actions = FocusWindowActions(
        showSettings: { [weak self] in self?.openSettings() },
        showStats: { [weak self] in self?.showStats() },
        showTimer: { [weak self] in self?.showTimer() }
    )

    init(model: FocusModel, host: XCastHosting, moduleID: String) {
        self.model = model
        self.host = host
        self.moduleID = moduleID
        super.init()
        statusMenu.delegate = self
        statusMenu.autoenablesItems = false

        model.wantsFullRefresh = { [weak self] in self?.statsWindow?.isVisible == true }
        model.wantsTicks = { [weak self] in self?.displayNeedsTicks() ?? true }
        model.onAttention = { [weak self] in self?.showTimer() }
        model.onPrompt = { [weak self] prompt in self?.present(prompt) }

        model.objectWillChange
            .sink { [weak self] _ in
                MainThread.next {
                    self?.refreshAll()
                }
            }
            .store(in: &cancellables)
        model.ticker
            .sink { [weak self] _ in self?.refreshStatus() }
            .store(in: &cancellables)

        installMonitors()
        model.activate()
        refreshAll()
        if let prompt = model.pendingPrompt {
            MainThread.next { [weak self] in
                self?.present(prompt)
            }
        }
    }

    func teardown() {
        tearingDown = true
        model.deactivate()
        model.wantsFullRefresh = nil
        model.wantsTicks = nil
        model.onAttention = nil
        model.onPrompt = nil
        cancellables.removeAll()
        hotKey = nil
        hotKeyPreset = nil
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        flagsMonitor = nil
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        removeFloater()
        if let window = mainWindow {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.keyHandler = nil
            window.delegate = nil
            window.orderOut(nil)
            window.contentViewController = nil
        }
        mainWindow = nil
        if let window = statsWindow {
            window.delegate = nil
            window.orderOut(nil)
            window.contentViewController = nil
        }
        statsWindow = nil
        host.setMenuBarStatus(nil, for: moduleID)
        promptOpen = false
    }

    func openSettings() { host.openSettings(moduleID) }

    func refreshAll() {
        guard !tearingDown else { return }
        refreshStatus()
        refreshFloater()
        applyWindowSettings()
        installHotkeyIfNeeded()
    }

    func showTimer() {
        NSApp.activate()
        let window = mainWindow ?? makeMainWindow()
        window.makeKeyAndOrderFront(nil)
    }

    func showStats() {
        NSApp.activate()
        if statsWindow == nil {
            let host = NSHostingController(rootView: StatsView().environmentObject(model))
            let window = NSWindow(contentViewController: host)
            window.title = "Weekly Focus Stats"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 920, height: 520))
            window.minSize = NSSize(width: 760, height: 470)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.appearance = model.appearance.nsAppearance
            window.center()
            statsWindow = window
        }
        statsWindow?.makeKeyAndOrderFront(nil)
    }

    func makeMainWindow() -> FocusWindow {
        let host = NSHostingController(rootView: MainView(actions: actions).environmentObject(model))
        let window = FocusWindow(contentViewController: host)
        window.title = "Focus Timer"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenNone)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.setContentSize(MainView.size)
        window.contentMinSize = MainView.size
        window.contentMaxSize = MainView.size
        window.backgroundColor = NSColor(name: nil) { appearance in
            FocusColor.background(dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
        window.setFrameAutosaveName("XCast.FocusTimer")
        if !window.setFrameUsingName("XCast.FocusTimer") { window.center() }
        window.delegate = self
        window.keyHandler = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        installHeaderMenuButton(on: window)
        occlusionObserver = MainThread.observe(NSWindow.didChangeOcclusionStateNotification, object: window) { [weak self] in
            guard let self, let window = self.mainWindow, window.occlusionState.contains(.visible) else { return }
            self.model.now = Date()
            self.model.objectWillChange.send()
        }
        mainWindow = window
        applyWindowSettings()
        return window
    }

    func applyWindowSettings() {
        let appearance = model.appearance.nsAppearance
        if let mainWindow {
            mainWindow.level = model.pinOnTop ? .floating : .normal
            if mainWindow.appearance != appearance { mainWindow.appearance = appearance }
        }
        if let statsWindow, statsWindow.appearance != appearance { statsWindow.appearance = appearance }
        if let floater, floater.appearance != appearance { floater.appearance = appearance }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) else { return false }
        let shift = flags.contains(.shift)
        switch (event.charactersIgnoringModifiers?.lowercased() ?? "", shift) {
        case ("t", false): model.startTomato()
        case ("b", false): model.startShortBreak()
        case ("l", true): model.startLongBreak()
        case ("p", false): model.togglePause()
        case (".", false): model.stop()
        case ("s", true): showStats()
        case (",", false): openSettings()
        case ("w", false): mainWindow?.performClose(nil)
        default: return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === statsWindow {
            Task { [weak self] in
                guard let self, self.statsWindow === window else { return }
                window.delegate = nil
                window.contentViewController = nil
                self.statsWindow = nil
            }
        } else if window === mainWindow, !promptOpen {
            Task { [weak self] in
                guard let self, let focusWindow = self.mainWindow, focusWindow === window, !self.promptOpen else { return }
                if let occlusionObserver = self.occlusionObserver {
                    NotificationCenter.default.removeObserver(occlusionObserver)
                    self.occlusionObserver = nil
                }
                focusWindow.keyHandler = nil
                focusWindow.delegate = nil
                focusWindow.contentViewController = nil
                self.mainWindow = nil
            }
        }
    }

    func installHeaderMenuButton(on window: NSWindow) {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 44, height: 22))
        button.isBordered = false
        button.image = MenuBarArtwork.headerMenuImage()
        button.imageScaling = .scaleProportionallyDown
        button.imagePosition = .imageOnly
        button.bezelStyle = .accessoryBar
        button.target = self
        button.action = #selector(popHeaderMenu(_:))
        button.setAccessibilityLabel("Menu")
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        accessory.view = button
        window.addTitlebarAccessoryViewController(accessory)
    }

    @objc func popHeaderMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, "Focus Timer Settings…", #selector(menuSettings))
        add(menu, "Weekly Stats", #selector(menuStats))
        menu.addItem(.separator())
        add(menu, "Start Long Break", #selector(menuStartLong), enabled: model.controlsEnabled)
        add(menu, model.pinOnTop ? "Unpin Window" : "Pin Window on Top", #selector(menuTogglePin))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    func present(_ prompt: Prompt) {
        guard !promptOpen, !tearingDown else { return }
        showTimer()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !self.tearingDown, !self.promptOpen, let window = self.mainWindow else { return }
            self.promptOpen = true
            let alert = NSAlert()
            alert.messageText = prompt.title
            alert.informativeText = prompt.detail
            alert.addButton(withTitle: prompt.primary)
            alert.addButton(withTitle: "5 More Minutes")
            alert.addButton(withTitle: "Stop")
            alert.beginSheetModal(for: window) { [weak self] response in
                guard let self, !self.tearingDown else { return }
                self.promptOpen = false
                self.model.pendingPrompt = nil
                switch response {
                case .alertFirstButtonReturn: self.model.respond(.primary)
                case .alertSecondButtonReturn: self.model.respond(.snooze)
                default: self.model.respond(.stop)
                }
            }
        }
    }

    func refreshFloater() {
        if model.showBreakFloater {
            if floater == nil {
                let side = BreakFloaterView.side
                let panel = NSPanel.floating(
                    frame: NSRect(x: 0, y: 0, width: side, height: side),
                    level: .floating,
                    hasShadow: false,
                    movableByBackground: true
                )
                panel.isFloatingPanel = true
                panel.hidesOnDeactivate = false
                panel.isReleasedWhenClosed = false
                panel.appearance = model.appearance.nsAppearance
                let host = NSHostingView(rootView: BreakFloaterView(actions: actions).environmentObject(model))
                host.frame = NSRect(x: 0, y: 0, width: side, height: side)
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
                if let x = model.floaterX, let y = model.floaterY {
                    panel.setFrameOrigin(NSPoint(x: x, y: y))
                } else if let screen = NSScreen.main?.visibleFrame {
                    panel.setFrameOrigin(NSPoint(x: screen.maxX - side - 8, y: screen.maxY - side - 4))
                }
                floaterObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, let panel = self.floater else { return }
                        self.model.rememberFloater(origin: panel.frame.origin)
                    }
                }
                floater = panel
            }
            if floater?.isVisible != true { floater?.orderFrontRegardless() }
        } else {
            removeFloater()
        }
    }

    func removeFloater() {
        if let floaterObserver { NotificationCenter.default.removeObserver(floaterObserver) }
        floaterObserver = nil
        guard let panel = floater else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        floater = nil
    }

    func installHotkeyIfNeeded() {
        let preset = model.hotkey
        guard preset != hotKeyPreset else { return }
        hotKeyPreset = preset
        hotKey = nil
        guard let combo = preset.combo else { return }
        hotKey = HotKey(combo: combo) { [weak self] in
            self?.showTimer()
        }
        if hotKey == nil { NSLog("XCast Focus Timer: could not register \(combo.displayString)") }
    }

    func installMonitors() {
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let down = event.modifierFlags.contains(.option)
            if let model = self?.model, model.optionDown != down { model.optionDown = down }
            return event
        }
        workspaceObserver = MainThread.observe(
            NSWorkspace.didActivateApplicationNotification, in: NSWorkspace.shared.notificationCenter,
            extract: { note in (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier }
        ) { [weak self] pid in
            guard let pid, let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            if self?.model.shouldHide(bundleID: app.bundleIdentifier, name: app.localizedName) == true {
                app.hide()
            }
        }
    }

    func displayNeedsTicks() -> Bool {
        if model.showStatusItem, model.menuBarText != nil { return true }
        if model.isOvertime { return true }
        if floater?.isVisible == true { return true }
        for window in [mainWindow, statsWindow] {
            if let window, window.isVisible, window.occlusionState.contains(.visible) { return true }
        }
        return false
    }

    func refreshStatus() {
        guard model.showStatusItem, model.phase != nil || model.menuBarText != nil else {
            host.setMenuBarStatus(nil, for: moduleID)
            return
        }
        host.setMenuBarStatus(MenuBarStatus(symbol: "timer", text: model.menuBarText,
                                            image: MenuBarArtwork.image(overtime: model.isOvertime), importance: .timer),
                              for: moduleID)
    }

}
