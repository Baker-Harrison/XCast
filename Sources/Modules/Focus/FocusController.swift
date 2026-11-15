import AppKit
import Combine
import SwiftUI
import XCastKit

/// Everything Focus Timer puts on screen while it runs: its menu bar clock, the timer and
/// stats windows, the break floater and the end-of-session alert, plus its hotkey and monitors.
/// Created by `FocusModule.start()` and torn down completely by `teardown()`.
@MainActor
final class FocusController: NSObject, NSMenuDelegate, NSWindowDelegate {
    let model: FocusModel
    private let statusMenu = NSMenu()
    private var statusItem: NSStatusItem?
    private var mainWindow: FocusWindow?
    private var statsWindow: NSWindow?
    private var floater: NSPanel?
    private var hotKey: HotKey?
    private var hotKeyPreset: HotkeyPreset?
    private var cancellables = Set<AnyCancellable>()
    private var flagsMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?
    private var occlusionObserver: NSObjectProtocol?
    private var floaterObserver: NSObjectProtocol?
    private var promptOpen = false
    private var tearingDown = false
    private var lastOvertime: Bool?

    private lazy var actions = FocusWindowActions(
        showSettings: { XCastHost.openSettings("focus") },
        showStats: { [weak self] in self?.showStats() },
        showTimer: { [weak self] in self?.showTimer() }
    )

    init(model: FocusModel) {
        self.model = model
        super.init()
        statusMenu.delegate = self
        statusMenu.autoenablesItems = false

        model.wantsFullRefresh = { [weak self] in self?.statsWindow?.isVisible == true }
        model.wantsTicks = { [weak self] in self?.displayNeedsTicks() ?? true }
        model.onAttention = { [weak self] in self?.showTimer() }
        model.onPrompt = { [weak self] prompt in self?.present(prompt) }

        model.objectWillChange
            .sink { [weak self] _ in
                // objectWillChange fires before the change lands; read the new values next turn.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.refreshAll() }
                }
            }
            .store(in: &cancellables)
        // Ticks only need to touch the menu bar text, not rebuild anything else.
        model.ticker
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refreshStatus() } }
            .store(in: &cancellables)

        installMonitors()
        model.activate()
        refreshAll()
        if let prompt = model.pendingPrompt {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.present(prompt) }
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
        removeStatusItem()
        promptOpen = false
    }

    private func refreshAll() {
        guard !tearingDown else { return }
        refreshStatus()
        refreshFloater()
        applyWindowSettings()
        installHotkeyIfNeeded()
    }

    // MARK: Windows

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

    private func makeMainWindow() -> FocusWindow {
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
        window.keyHandler = { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? false }
        }
        installHeaderMenuButton(on: window)
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.mainWindow, window.occlusionState.contains(.visible) else { return }
                self.model.now = Date()
                self.model.objectWillChange.send()
            }
        }
        mainWindow = window
        applyWindowSettings()
        return window
    }

    private func applyWindowSettings() {
        let appearance = model.appearance.nsAppearance
        if let mainWindow {
            mainWindow.level = model.pinOnTop ? .floating : .normal
            if mainWindow.appearance != appearance { mainWindow.appearance = appearance }
        }
        if let statsWindow, statsWindow.appearance != appearance { statsWindow.appearance = appearance }
        if let floater, floater.appearance != appearance { floater.appearance = appearance }
    }

    /// The standalone app's Session menu shortcuts, while the timer window is key.
    private func handleKey(_ event: NSEvent) -> Bool {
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
        case (",", false): XCastHost.openSettings("focus")
        case ("w", false): mainWindow?.performClose(nil)
        default: return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        // Drop the stats tree once closed; it is rebuilt on demand.
        guard let window = notification.object as? NSWindow, window === statsWindow else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.statsWindow === window else { return }
                window.contentViewController = nil
                self.statsWindow = nil
            }
        }
    }

    private func installHeaderMenuButton(on window: NSWindow) {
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

    @objc private func popHeaderMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, "Focus Timer Settings…", #selector(menuSettings))
        add(menu, "Weekly Stats", #selector(menuStats))
        menu.addItem(.separator())
        add(menu, "Start Long Break", #selector(menuStartLong), enabled: model.controlsEnabled)
        add(menu, model.pinOnTop ? "Unpin Window" : "Pin Window on Top", #selector(menuTogglePin))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    // MARK: End-of-session alert

    private func present(_ prompt: Prompt) {
        guard !promptOpen, !tearingDown else { return }
        showTimer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.tearingDown, !self.promptOpen, let window = self.mainWindow else { return }
                self.promptOpen = true
                let alert = NSAlert()
                alert.messageText = prompt.title
                alert.informativeText = prompt.detail
                alert.addButton(withTitle: prompt.primary)
                alert.addButton(withTitle: "5 More Minutes")
                alert.addButton(withTitle: "Stop")
                alert.beginSheetModal(for: window) { [weak self] response in
                    MainActor.assumeIsolated {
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
        }
    }

    // MARK: Break floater

    private func refreshFloater() {
        if model.showBreakFloater {
            if floater == nil {
                let side = BreakFloaterView.side
                let panel = NSPanel(
                    contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                panel.isFloatingPanel = true
                panel.level = .floating
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                panel.isMovableByWindowBackground = true
                panel.backgroundColor = .clear
                panel.isOpaque = false
                panel.hasShadow = false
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
                    forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard let self, let panel = note.object as? NSPanel, panel === self.floater else { return }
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

    private func removeFloater() {
        if let floaterObserver { NotificationCenter.default.removeObserver(floaterObserver) }
        floaterObserver = nil
        guard let panel = floater else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        floater = nil
    }

    // MARK: Hotkey and monitors

    private func installHotkeyIfNeeded() {
        let preset = model.hotkey
        guard preset != hotKeyPreset else { return }
        hotKeyPreset = preset
        hotKey = nil
        guard let combo = preset.combo else { return }
        hotKey = HotKey(combo: combo) { [weak self] in
            MainActor.assumeIsolated { self?.showTimer() }
        }
        if hotKey == nil { NSLog("XCast Focus Timer: could not register \(combo.displayString)") }
    }

    private func installMonitors() {
        // Holding Option turns the timer window's Stop buttons into Pause.
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let down = event.modifierFlags.contains(.option)
            MainActor.assumeIsolated {
                if let model = self?.model, model.optionDown != down { model.optionDown = down }
            }
            return event
        }
        // Blocked apps are hidden when you switch to them during a focus session.
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated {
                if self?.model.shouldHide(bundleID: app.bundleIdentifier, name: app.localizedName) == true {
                    app.hide()
                }
            }
        }
    }

    /// True when a visible surface shows the live time: menu bar clock, floater, or an open window.
    private func displayNeedsTicks() -> Bool {
        if statusItem != nil, model.menuBarText != nil { return true }
        if model.isOvertime { return true }
        if floater?.isVisible == true { return true }
        for window in [mainWindow, statsWindow] {
            if let window, window.isVisible, window.occlusionState.contains(.visible) { return true }
        }
        return false
    }

    // MARK: Status item

    private func refreshStatus() {
        guard model.showStatusItem else { removeStatusItem(); return }
        let item = ensureStatusItem()
        guard let button = item.button else { return }
        let overtime = model.isOvertime
        if lastOvertime != overtime || button.image == nil {
            button.image = MenuBarArtwork.image(overtime: overtime)
            button.imagePosition = .imageLeading
            lastOvertime = overtime
        }
        let title = model.menuBarText.map { " \($0)" } ?? ""
        if button.title != title { button.title = title }
        let tip = "Focus Timer: \(model.headerTitle)"
        if button.toolTip != tip { button.toolTip = tip }
    }

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem { return statusItem }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.setAccessibilityLabel("Focus Timer")
        item.menu = statusMenu
        statusItem = item
        lastOvertime = nil
        return item
    }

    private func removeStatusItem() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    // MARK: Menus

    /// The "Focus Timer" submenu for XCast's own menu bar menu.
    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Focus Timer", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    // Rebuilt every time it opens so the items match what the timer is doing.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        model.now = Date()
        let enabled = model.controlsEnabled

        let status = model.phase != nil ? "\(model.headerTitle) · \(model.bigTime)" : model.headerTitle
        let header = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if !model.goal.isEmpty {
            let goal = NSMenuItem(title: model.goal.replacingOccurrences(of: "\n", with: " "), action: nil, keyEquivalent: "")
            goal.isEnabled = false
            menu.addItem(goal)
        }
        menu.addItem(.separator())

        if model.phase == .tomato {
            add(menu, "Stop Focus Session", #selector(menuStop), enabled: enabled)
        } else {
            add(menu, "Start Focus Session", #selector(menuStartTomato), enabled: enabled)
        }
        if let phase = model.phase, phase.isBreak {
            add(menu, "Stop Break", #selector(menuStop), enabled: enabled)
        } else if model.upcoming == .longBreak {
            add(menu, "Start Long Break", #selector(menuStartLong), enabled: enabled)
        } else {
            add(menu, "Start Break", #selector(menuStartBreak), enabled: enabled)
        }
        if model.phase != nil, enabled {
            add(menu, model.pausedRemaining == nil ? "Pause" : "Resume", #selector(menuPause))
        }
        menu.addItem(.separator())
        add(menu, "Show Focus Timer", #selector(menuShow))
        add(menu, "Weekly Stats", #selector(menuStats))
        if menu === statusMenu {
            menu.addItem(.separator())
            add(menu, "Focus Timer Settings…", #selector(menuSettings))
        }
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, enabled: Bool = true) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc private func menuStartTomato() { model.startTomato() }
    @objc private func menuStartBreak() { model.startShortBreak() }
    @objc private func menuStartLong() { model.startLongBreak() }
    @objc private func menuPause() { model.togglePause() }
    @objc private func menuStop() { model.stop() }
    @objc private func menuShow() { showTimer() }
    @objc private func menuStats() { showStats() }
    @objc private func menuSettings() { XCastHost.openSettings("focus") }
    @objc private func menuTogglePin() { model.pinOnTop.toggle() }
}
