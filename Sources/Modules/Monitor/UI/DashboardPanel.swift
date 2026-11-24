import AppKit
import SwiftUI
import XCastKit

@MainActor
final class DashboardPanel: NSObject, NSWindowDelegate {
    static let teardownDelay: TimeInterval = 30

    private final class Panel: NSPanel {
        var onCancel: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel?() }
    }

    private var panel: Panel?
    private var teardown: Task<Void, Never>?
    private var topLeft: NSPoint?
    private let makeContent: () -> AnyView
    private unowned let services: MonitorServices

    init(services: MonitorServices, content: @escaping () -> AnyView) {
        self.services = services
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
            let root = Dashboard()
                .monitorEnvironment(services)
                .background(DashboardGlassBackdrop())
                .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.popoverRadius, style: .continuous))
            let controller = NSHostingController(rootView: AnyView(root))
            controller.sizingOptions = [.standardBounds]
            panel.contentViewController = controller
        }
        services.monitor.setDropdownOpen(true)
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
        services.monitor.setDropdownOpen(false)
        scheduleTeardown()
    }

    func remove() {
        teardown?.cancel()
        teardown = nil
        if let panel {
            if panel.isVisible { services.monitor.setDropdownOpen(false) }
            panel.delegate = nil
            panel.orderOut(nil)
            panel.contentViewController = nil
        }
        panel = nil
    }

    private func makePanel() -> Panel {
        let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: Dashboard.width, height: 400),
                          styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()
        return false
    }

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
        teardown = MainThread.after(Self.teardownDelay) { [weak self] in
            guard let self, let panel = self.panel, !panel.isVisible else { return }
            self.teardown = nil
            panel.contentViewController = nil
            services.monitor.releaseDropdownData()
        }
    }
}

private struct DashboardGlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> XCastSurfaceView {
        XCastSurfaceView(frame: .zero, cornerRadius: XCastMetrics.popoverRadius)
    }

    func updateNSView(_ nsView: XCastSurfaceView, context: Context) {}
}

@MainActor
final class DashboardPresenter {
    private unowned let services: MonitorServices
    private var labelShown = false
    private let panel: DashboardPanel

    init(services: MonitorServices) {
        self.services = services
        panel = DashboardPanel(services: services) { [unowned services] in AnyView(Dashboard().monitorEnvironment(services)) }
        services.presenter = self
    }

    var isShown: Bool { panel.isShown }

    func setStatusItemVisible(_ visible: Bool) {
        guard visible != labelShown else { return }
        labelShown = visible
        if visible {
            services.renderer.attach()
            services.monitor.labelBecameVisible()
        } else {
            services.renderer.detach()
        }
    }

    func showDashboard(expanding kind: ModuleKind? = nil) {
        if let kind { services.dashboard.expanded.insert(kind) }
        panel.show()
    }

    func closeAll() {
        panel.close()
    }

    func teardown() {
        if labelShown { services.renderer.detach() }
        labelShown = false
        panel.remove()
        if services.presenter === self { services.presenter = nil }
    }
}
