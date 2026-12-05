import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class GreenButtonMenu {
    private static let restDelay: TimeInterval = 0.08
    private let store: Store, engine: WindowEngine, context: ModuleContext
    private var monitor: Any?, panel: NSPanel?, timer: Timer?, restTimer: Timer?
    private var hoverButtonFrame: CGRect?, pendingWindow: ManagedWindow?
    private var lastMove = Date.distantPast, setting: AnyCancellable?, accessibilityStamp = Date.distantPast, accessibilityCached = false

    init(store: Store, engine: WindowEngine, context: ModuleContext) { self.store = store; self.engine = engine; self.context = context }

    func start() {
        guard setting == nil else { return }
        setting = store.publisher(\.showGreenButtonMenu).sink { [weak self] on in on ? self?.installMonitor() : self?.removeMonitor() }
    }

    func stop() { setting = nil; removeMonitor() }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] e in
            if e.type == .leftMouseDown { self?.dismiss() } else { self?.moved() }
        }
    }

    private func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; dismiss(); pendingWindow = nil }

    private func accessibilityGranted() -> Bool {
        let now = Date()
        if now.timeIntervalSince(accessibilityStamp) > 1 { accessibilityCached = context.isGranted(.accessibility); accessibilityStamp = now }
        return accessibilityCached
    }

    private func moved() {
        guard store.showGreenButtonMenu, accessibilityGranted() else { dismiss(); return }
        let flags = NSEvent.modifierFlags
        if (store.greenButtonModifier == .control && flags.contains(.control)) || (store.greenButtonModifier == .command && flags.contains(.command)) { dismiss(); return }
        let loc = NSEvent.mouseLocation
        if let p = panel, p.isVisible {
            let keep = p.frame.insetBy(dx: -6, dy: -10).union(hoverButtonFrame.map { WindowEngine.fromAX($0).insetBy(dx: -4, dy: -4) } ?? .zero)
            if !keep.contains(loc) { dismiss() }
            return
        }
        if let bf = hoverButtonFrame {
            if WindowEngine.fromAX(bf).insetBy(dx: -2, dy: -2).contains(loc) { return }
            clearHover()
        }
        lastMove = Date()
        if restTimer == nil { scheduleRestCheck(after: Self.restDelay) }
    }

    private func scheduleRestCheck(after delay: TimeInterval) {
        restTimer = MainThread.once(after: delay, tolerance: 0.02) { [weak self] in self?.restCheck() }
    }

    private func restCheck() {
        restTimer = nil
        let still = Date().timeIntervalSince(lastMove)
        if still < Self.restDelay { scheduleRestCheck(after: Self.restDelay - still); return }
        hitTest()
    }

    private func clearHover() { timer?.invalidate(); hoverButtonFrame = nil }

    private func hitTest() {
        guard monitor != nil, store.showGreenButtonMenu, accessibilityGranted(), panel?.isVisible != true else { return }
        let loc = NSEvent.mouseLocation, axP = WindowEngine.axPoint(from: loc)
        var el: AXUIElement?
        guard WindowEngine.canHitTest(cocoaPoint: loc), WindowEngine.mightHitWindow(at: axP, maxTopOffset: 44, maxLeftOffset: 120),
              AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(axP.x), Float(axP.y), &el) == .success, let e = el else { clearHover(); return }
        var sub: CFTypeRef?; AXUIElementCopyAttributeValue(e, kAXSubroleAttribute as CFString, &sub)
        guard let sr = sub as? String, sr == kAXZoomButtonSubrole as String || sr == "AXFullScreenButton" else { clearHover(); return }
        if hoverButtonFrame != nil && timer?.isValid == true { return }
        var win: CFTypeRef?, pid: pid_t = 0
        AXUIElementCopyAttributeValue(e, kAXWindowAttribute as CFString, &win); AXUIElementGetPid(e, &pid)
        pendingWindow = CFCast.element(win).map { ManagedWindow(element: $0, pid: pid) }
        hoverButtonFrame = ManagedWindow(element: e, pid: pid).frame
        timer?.invalidate()
        timer = MainThread.once(after: max(0, store.greenButtonDelay - Self.restDelay)) { [weak self] in self?.present() }
    }

    private func present() {
        guard let w = pendingWindow, let bf = hoverButtonFrame, let wf = w.frame, let screen = engine.screen(containing: wf) else { return }
        let axis = WindowEngine.axis(of: screen)
        let cmds = store.commands(axis).filter { !$0.isHiddenFeature && ($0.kind == .divider || $0.inGreenButtonMenu) }
        guard !cmds.isEmpty else { return }
        let canRestore = engine.canRestore(w), multi = NSScreen.screens.count > 1
        let view = GreenMenuView(commands: cmds, axis: axis, appearance: store.greenButtonAppearance, enabled: { c in
            switch c.special { case .nextDisplay, .previousDisplay: multi; case .restore: canRestore; default: true }
        }) { [weak self, engine] cmd in
            self?.dismiss()
            if let failure = engine.perform(cmd, on: w), failure != .ignored { NSSound.beep() }
        }
        let host = NSHostingView(rootView: view), size = host.fittingSize, anchor = WindowEngine.fromAX(bf), vis = screen.visibleFrame
        let origin = CGPoint(x: min(max(anchor.midX - 26, vis.minX + 4), max(vis.minX + 4, vis.maxX - size.width - 4)),
                             y: min(max(anchor.minY - size.height - 1, vis.minY + 4), max(vis.minY + 4, vis.maxY - size.height - 4)))
        let p = NSPanel.floating(frame: CGRect(origin: origin, size: size), content: host, level: .popUpMenu, collectionBehavior: [])
        p.orderFrontRegardless(); panel = p
    }

    func dismiss() { clearHover(); restTimer?.invalidate(); restTimer = nil; panel?.orderOut(nil); panel = nil }
}
