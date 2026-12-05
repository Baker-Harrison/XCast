import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class FocusController: NSObject, NSMenuDelegate {
    private struct MenuBarKey: Equatable { let visible: Bool; let text: String?; let overtime: Bool }

    let model: FocusModel, host: XCastHosting, moduleID: String
    let statusMenu = NSMenu()
    var floater: NSPanel?, hotKey: HotKey?, hotKeyPreset: HotkeyPreset?
    var cancellables = Set<AnyCancellable>()
    var workspaceObserver: NSObjectProtocol?, floaterObserver: NSObjectProtocol?
    var tearingDown = false
    private var lastMenuBarKey: MenuBarKey?

    init(model: FocusModel, host: XCastHosting, moduleID: String) {
        self.model = model; self.host = host; self.moduleID = moduleID
        super.init()
        statusMenu.delegate = self
        statusMenu.autoenablesItems = false
        model.wantsTicks = { [weak self] in self?.displayNeedsTicks() ?? true }
        model.onAttention = { [weak self] in self?.showTimer() }
        model.onPrompt = { [weak self] _ in self?.showTimer() }

        Publishers.Merge4(
            model.$phase.map { _ in () }.eraseToAnyPublisher(),
            model.$pausedRemaining.map { _ in () }.eraseToAnyPublisher(),
            model.$endDate.map { _ in () }.eraseToAnyPublisher(),
            model.settingsStore.changes.map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] _ in MainThread.next { self?.refreshAll() } }
        .store(in: &cancellables)

        model.ticker.sink { [weak self] _ in self?.refreshStatus() }.store(in: &cancellables)
        installMonitors()
        model.activate()
        refreshAll()
        if model.pendingPrompt != nil { MainThread.next { [weak self] in self?.showTimer() } }
    }

    func teardown() {
        tearingDown = true
        model.deactivate()
        model.wantsTicks = nil; model.onAttention = nil; model.onPrompt = nil
        cancellables.removeAll(); hotKey = nil; hotKeyPreset = nil
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
        removeFloater()
        lastMenuBarKey = nil
        host.setMenuBarStatus(nil, for: moduleID)
    }

    func openSettings() { host.openSettings(moduleID) }
    func showTimer() { model.selectedTab = .timer; host.openWorkspace(moduleID) }
    func showStats() { model.selectedTab = .stats; host.openWorkspace(moduleID) }

    func refreshAll() {
        guard !tearingDown else { return }
        refreshStatus()
        refreshFloater()
        if let floater, floater.appearance != model.appearance.nsAppearance { floater.appearance = model.appearance.nsAppearance }
        installHotkeyIfNeeded()
    }

    func refreshFloater() {
        guard model.showBreakFloater else { removeFloater(); return }
        if floater == nil {
            let side = BreakFloaterView.side
            let panel = NSPanel.floating(frame: NSRect(x: 0, y: 0, width: side, height: side),
                                         level: .floating, hasShadow: false, movableByBackground: true)
            panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
            panel.appearance = model.appearance.nsAppearance
            let host = NSHostingView(rootView: BreakFloaterView(onOpen: { [weak self] in self?.showTimer() }).environmentObject(model))
            host.frame = NSRect(x: 0, y: 0, width: side, height: side); host.autoresizingMask = [.width, .height]
            panel.contentView = host
            if let x = model.floaterOriginX, let y = model.floaterOriginY {
                panel.setFrameOrigin(NSPoint(x: x, y: y))
            } else if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: screen.maxX - side - 8, y: screen.maxY - side - 4))
            }
            floaterObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let panel = self.floater else { return }
                    self.model.rememberFloater(origin: panel.frame.origin)
                }
            }
            floater = panel
        }
        if floater?.isVisible != true { floater?.orderFrontRegardless() }
    }

    func removeFloater() {
        if let floaterObserver { NotificationCenter.default.removeObserver(floaterObserver) }
        floaterObserver = nil
        floater?.orderOut(nil); floater?.contentView = nil; floater = nil
    }

    func installHotkeyIfNeeded() {
        let preset = model.hotkey
        guard preset != hotKeyPreset else { return }
        hotKeyPreset = preset; hotKey = nil
        guard let combo = preset.combo else { return }
        hotKey = HotKey(combo: combo) { [weak self] in self?.showTimer() }
        if hotKey == nil { NSLog("XCast Focus Timer: could not register \(combo.displayString)") }
    }

    func installMonitors() {
        workspaceObserver = MainThread.observe(
            NSWorkspace.didActivateApplicationNotification, in: NSWorkspace.shared.notificationCenter,
            extract: { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier }
        ) { [weak self] pid in
            guard let pid, let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  self?.model.shouldHide(bundleID: app.bundleIdentifier, name: app.localizedName) == true else { return }
            app.hide()
        }
    }

    func displayNeedsTicks() -> Bool {
        (model.showStatusItem && model.menuBarText != nil) || model.isOvertime || floater?.isVisible == true
    }

    func refreshStatus() {
        let visible = model.showStatusItem && (model.phase != nil || model.menuBarText != nil)
        let text = visible ? model.menuBarText : nil
        let overtime = visible ? model.isOvertime : false
        let key = MenuBarKey(visible: visible, text: text, overtime: overtime)
        guard key != lastMenuBarKey else { return }
        lastMenuBarKey = key
        guard visible else { host.setMenuBarStatus(nil, for: moduleID); return }
        host.setMenuBarStatus(MenuBarStatus(symbol: "timer", text: text, image: MenuBarArtwork.image(overtime: overtime), importance: .timer), for: moduleID)
    }
}
