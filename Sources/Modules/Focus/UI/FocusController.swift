import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class FocusController: NSObject, NSMenuDelegate {
    let model: FocusModel, host: XCastHosting, moduleID: String
    var floater: NSPanel?, hotKey: HotKey?, hotKeyPreset: HotkeyPreset?
    var cancellables = Set<AnyCancellable>(), workspaceObserver: NSObjectProtocol?, floaterObserver: NSObjectProtocol?, tearingDown = false

    init(model: FocusModel, host: XCastHosting, moduleID: String) {
        self.model = model; self.host = host; self.moduleID = moduleID
        super.init()
        model.wantsTicks = { [weak self] in self?.displayNeedsTicks() ?? true }
        model.onAttention = { [weak self] in self?.showTimer() }
        model.onPrompt = { [weak self] _ in self?.showTimer() }
        Publishers.Merge4(model.$phase.map { _ in () }, model.$pausedRemaining.map { _ in () }, model.$endDate.map { _ in () }, model.settingsStore.changes.map { _ in () })
            .sink { [weak self] _ in MainThread.next { self?.refreshAll() } }.store(in: &cancellables)
        model.ticker.sink { [weak self] _ in self?.refreshStatus() }.store(in: &cancellables)
        workspaceObserver = MainThread.observe(NSWorkspace.didActivateApplicationNotification, in: NSWorkspace.shared.notificationCenter,
                                               extract: { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier }) { [weak self] pid in
            guard let pid, let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  self?.model.shouldHide(bundleID: app.bundleIdentifier, name: app.localizedName) == true else { return }
            app.hide()
        }
        model.activate(); refreshAll()
        if model.pendingPrompt != nil { MainThread.next { [weak self] in self?.showTimer() } }
    }

    func teardown() {
        tearingDown = true; model.deactivate(); model.wantsTicks = nil; model.onAttention = nil; model.onPrompt = nil
        cancellables.removeAll(); hotKey = nil; hotKeyPreset = nil
        if let obs = workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs); workspaceObserver = nil }
        removeFloater(); host.setMenuBarStatus(nil, for: moduleID)
    }

    func showTimer() { model.selectedTab = .timer; host.openWorkspace(moduleID) }
    func showStats() { model.selectedTab = .stats; host.openWorkspace(moduleID) }
    func displayNeedsTicks() -> Bool { (model.showStatusItem && model.menuBarText != nil) || model.isOvertime || floater?.isVisible == true }

    func refreshAll() {
        guard !tearingDown else { return }
        refreshStatus(); refreshFloater()
        if let floater, floater.appearance != model.appearance.nsAppearance { floater.appearance = model.appearance.nsAppearance }
        if model.hotkey != hotKeyPreset {
            hotKeyPreset = model.hotkey; hotKey = nil
            if let combo = model.hotkey.combo {
                hotKey = HotKey(combo: combo) { [weak self] in self?.showTimer() }
                if hotKey == nil { NSLog("XCast Focus Timer: could not register \(combo.displayString)") }
            }
        }
    }

    func refreshFloater() {
        guard model.showBreakFloater else { removeFloater(); return }
        if floater == nil {
            let side = FocusRingView.floaterSide
            let panel = NSPanel.floating(frame: NSRect(x: 0, y: 0, width: side, height: side), level: .floating, hasShadow: false, movableByBackground: true)
            panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.appearance = model.appearance.nsAppearance
            let hosting = NSHostingView(rootView: FocusRingView(model: model, floaterOnOpen: { [weak self] in self?.showTimer() }))
            hosting.frame = NSRect(x: 0, y: 0, width: side, height: side); hosting.autoresizingMask = [.width, .height]; panel.contentView = hosting
            if let x = model.floaterOriginX, let y = model.floaterOriginY { panel.setFrameOrigin(NSPoint(x: x, y: y)) }
            else if let s = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: s.maxX - side - 8, y: s.maxY - side - 4)) }
            floaterObserver = MainThread.observe(NSWindow.didMoveNotification, object: panel) { [weak self] in
                if let origin = self?.floater?.frame.origin { self?.model.rememberFloater(origin: origin) }
            }
            floater = panel
        }
        if floater?.isVisible != true { floater?.orderFrontRegardless() }
    }

    func removeFloater() {
        if let obs = floaterObserver { NotificationCenter.default.removeObserver(obs); floaterObserver = nil }
        floater?.orderOut(nil); floater?.contentView = nil; floater = nil
    }

    func refreshStatus() {
        guard model.showStatusItem && (model.phase != nil || model.menuBarText != nil) else { host.setMenuBarStatus(nil, for: moduleID); return }
        host.setMenuBarStatus(MenuBarStatus(symbol: model.isOvertime ? "timer.circle.fill" : "timer", text: model.menuBarText, importance: .timer), for: moduleID)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems(); model.now = Date(); let en = model.controlsEnabled
        menu.addLabel(model.phase != nil ? "\(model.headerTitle) · \(model.bigTime)" : model.headerTitle)
        if !model.goal.isEmpty { menu.addLabel(model.goal.replacingOccurrences(of: "\n", with: " ")) }
        menu.addItem(.separator())
        if model.phase == .tomato { menu.addAction("Stop Focus Session", enabled: en) { [weak self] in self?.model.stop() } }
        else { menu.addAction("Start Focus Session", enabled: en) { [weak self] in self?.model.start(.tomato) } }
        if model.phase?.isBreak == true { menu.addAction("Stop Break", enabled: en) { [weak self] in self?.model.stop() } }
        else if model.upcoming == .longBreak { menu.addAction("Start Long Break", enabled: en) { [weak self] in self?.model.start(.longBreak) } }
        else { menu.addAction("Start Break", enabled: en) { [weak self] in self?.model.start(.shortBreak) } }
        if model.phase != nil, en { menu.addAction(model.isPaused ? "Resume" : "Pause") { [weak self] in self?.model.togglePause() } }
        menu.addItem(.separator())
        menu.addAction("Show Focus Timer") { [weak self] in self?.showTimer() }
        menu.addAction("Weekly Stats") { [weak self] in self?.showStats() }
    }
}
