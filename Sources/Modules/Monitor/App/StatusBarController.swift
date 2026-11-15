import AppKit
import SwiftUI
import XCastKit

/// System Monitor's own menu bar item: the live label, the dashboard on click and a short
/// menu on right-click.
final class StatusEntry: NSObject, NSPopoverDelegate {
    let item: NSStatusItem
    let popover = NSPopover()
    private let makeContent: () -> AnyView
    private var teardown: DispatchWorkItem?

    init(autosaveName: String, content: @escaping () -> AnyView) {
        makeContent = content
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = autosaveName
        item.behavior = []

        if let button = item.button {
            MenuBarRenderer.shared.attach(to: button)
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// Takes the item out of the menu bar and releases the dashboard right away.
    func remove() {
        teardown?.cancel()
        teardown = nil
        popover.delegate = nil
        if popover.isShown {
            popover.close()
            Monitor.shared.setDropdownOpen(false)
        }
        popover.contentViewController = nil
        MenuBarRenderer.shared.detach()
        NSStatusBar.system.removeStatusItem(item)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu(sender)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            DashboardPresenter.shared?.closeAll()
            showDashboard()
        }
    }

    var isShown: Bool { popover.isShown }

    func close() {
        if popover.isShown { popover.performClose(nil) }
    }

    @discardableResult
    func showDashboard() -> Bool {
        guard let button = item.button else { return false }
        if popover.isShown { return true }
        teardown?.cancel()
        teardown = nil
        // Reuse the view tree if the dropdown was closed recently: rebuilding it on every
        // open is the most expensive thing the dashboard does, and quick open/close is common.
        if popover.contentViewController == nil {
            let controller = NSHostingController(rootView: makeContent())
            controller.sizingOptions = [.preferredContentSize]
            popover.contentViewController = controller
        }
        Monitor.shared.setDropdownOpen(true)
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        return true
    }

    private func showMenu(_ button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "System Monitor Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Hide from Menu Bar", action: #selector(hide), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
    }

    func popoverDidClose(_ notification: Notification) {
        Monitor.shared.setDropdownOpen(false)
        scheduleTeardown()
    }

    /// How long a closed dropdown keeps its view tree before it is released.
    static let teardownDelay: TimeInterval = 30

    /// The dropdown's view tree only lives while it's open or was closed recently. Releasing it
    /// once after a quiet period (instead of on every close) keeps rapid toggling cheap while
    /// still giving the memory back when the dropdown isn't being used.
    private func scheduleTeardown() {
        teardown?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.popover.isShown else { return }
            self.teardown = nil
            self.popover.contentViewController = nil
            Monitor.shared.releaseDropdownData()
        }
        teardown = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.teardownDelay, execute: work)
    }

    @objc private func openSettings() { AppActions.openSettings() }
    @objc private func openActivityMonitor() { AppActions.openActivityMonitor() }
    @objc private func hide() {
        AppSettings.shared.config.statusItem = false
        XCastHost.showHUD("System Monitor is still in XCast’s menu", "gauge.with.dots.needle.67percent")
    }
}

/// The dashboard in a small floating panel, for when System Monitor has no menu bar item
/// (it's turned off) but the dashboard is opened from the launcher or XCast's menu.
final class DashboardPanel: NSObject, NSWindowDelegate {
    private final class Panel: NSPanel {
        var onCancel: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel?() }
    }

    private var panel: Panel?
    private var teardown: DispatchWorkItem?
    private var topLeft: NSPoint?
    private let makeContent: () -> AnyView

    init(content: @escaping () -> AnyView) {
        makeContent = content
        super.init()
    }

    var isShown: Bool { panel?.isVisible == true }

    func show() {
        teardown?.cancel()
        teardown = nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if panel.contentViewController == nil {
            let controller = NSHostingController(rootView: makeContent())
            // Unlike a popover, a window follows the content's own size limits.
            controller.sizingOptions = [.standardBounds]
            panel.contentViewController = controller
        }
        Monitor.shared.setDropdownOpen(true)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let width = max(panel.frame.width, Dashboard.width)
            let point = NSPoint(x: visible.maxX - width - 12, y: visible.maxY - 8)
            topLeft = point
            panel.setFrameTopLeftPoint(point)
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        Monitor.shared.setDropdownOpen(false)
        scheduleTeardown()
    }

    /// Closes the panel and releases it now.
    func remove() {
        teardown?.cancel()
        teardown = nil
        if let panel {
            if panel.isVisible { Monitor.shared.setDropdownOpen(false) }
            panel.delegate = nil
            panel.orderOut(nil)
            panel.contentViewController = nil
        }
        panel = nil
    }

    private func makePanel() -> Panel {
        let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: Dashboard.width, height: 400),
                          styleMask: [.titled, .closable, .utilityWindow],
                          backing: .buffered, defer: true)
        panel.title = "System Monitor"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    // Behaves like the menu bar dropdown: clicking elsewhere closes it.
    func windowDidResignKey(_ notification: Notification) { close() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()
        return false
    }

    /// Expanding a row grows the panel downwards, like the dropdown.
    func windowDidResize(_ notification: Notification) {
        guard let panel, let topLeft else { return }
        if panel.frame.origin.x != topLeft.x || panel.frame.maxY != topLeft.y { panel.setFrameTopLeftPoint(topLeft) }
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        topLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
    }

    private func scheduleTeardown() {
        teardown?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel, !panel.isVisible else { return }
            self.teardown = nil
            panel.contentViewController = nil
            Monitor.shared.releaseDropdownData()
        }
        teardown = work
        DispatchQueue.main.asyncAfter(deadline: .now() + StatusEntry.teardownDelay, execute: work)
    }
}

/// Owns System Monitor's status item (when it's on) and the dashboard panel used without it.
final class DashboardPresenter {
    static weak var shared: DashboardPresenter?
    private var entry: StatusEntry?
    private let panel = DashboardPanel(content: { AnyView(Dashboard()) })

    init() {
        Self.shared = self
    }

    var hasStatusItem: Bool { entry != nil }
    var isShown: Bool { entry?.isShown == true || panel.isShown }

    func setStatusItemVisible(_ visible: Bool) {
        if visible, entry == nil {
            panel.remove()
            entry = StatusEntry(autosaveName: "xcast.monitor", content: { AnyView(Dashboard()) })
            // Fill the new label now instead of on the next timer tick.
            Monitor.shared.labelBecameVisible()
        } else if !visible, let entry {
            entry.remove()
            self.entry = nil
        }
    }

    /// Opens the dashboard under the menu bar item, or in a panel when there is none.
    func showDashboard(expanding kind: ModuleKind? = nil) {
        if let kind { DashboardState.shared.expanded.insert(kind) }
        if let entry {
            panel.close()
            if entry.showDashboard() { return }
        }
        panel.show()
    }

    func toggleDashboard() {
        if isShown { closeAll() } else { showDashboard() }
    }

    func closeAll() {
        entry?.close()
        panel.close()
    }

    func teardown() {
        entry?.remove()
        entry = nil
        panel.remove()
        if Self.shared === self { Self.shared = nil }
    }
}
