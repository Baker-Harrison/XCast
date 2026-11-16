import AppKit
import SwiftUI
import XCastKit

/// The dashboard in a small floating panel under the menu bar, opened from XCast's menu or
/// the launcher.
@MainActor
final class DashboardPanel: NSObject, NSWindowDelegate {
    /// How long a closed dashboard keeps its view tree before it is released.
    static let teardownDelay: TimeInterval = 30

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
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.teardownDelay, execute: work)
    }
}

/// Owns System Monitor's stats in XCast's menu bar item (when they're on) and the dashboard panel.
@MainActor
final class DashboardPresenter {
    static weak var shared: DashboardPresenter?
    private var labelShown = false
    private let panel = DashboardPanel(content: { AnyView(Dashboard()) })

    init() {
        Self.shared = self
    }

    var hasStatusItem: Bool { labelShown }
    var isShown: Bool { panel.isShown }

    func setStatusItemVisible(_ visible: Bool) {
        guard visible != labelShown else { return }
        labelShown = visible
        if visible {
            MenuBarRenderer.shared.attach()
            // Fill the label now instead of on the next timer tick.
            Monitor.shared.labelBecameVisible()
        } else {
            MenuBarRenderer.shared.detach()
        }
    }

    func showDashboard(expanding kind: ModuleKind? = nil) {
        if let kind { DashboardState.shared.expanded.insert(kind) }
        panel.show()
    }

    func toggleDashboard() {
        if isShown { closeAll() } else { showDashboard() }
    }

    func closeAll() {
        panel.close()
    }

    func teardown() {
        if labelShown { MenuBarRenderer.shared.detach() }
        labelShown = false
        panel.remove()
        if Self.shared === self { Self.shared = nil }
    }
}
