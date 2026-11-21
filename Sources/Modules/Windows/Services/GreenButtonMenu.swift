import AppKit
import XCastKit
import Combine
import SwiftUI

@MainActor
final class GreenButtonMenu {
    private let store: Store
    private let engine: WindowEngine
    private let context: ModuleContext
    private var monitor: Any?
    private var panel: NSPanel?
    private var timer: Timer?
    private var hoverButtonFrame: CGRect?
    private var pendingWindow: ManagedWindow?
    private var restTimer: Timer?
    private var lastMove = Date.distantPast
    private static let restDelay: TimeInterval = 0.08
    private var setting: AnyCancellable?

    init(store: Store, engine: WindowEngine, context: ModuleContext) {
        self.store = store
        self.engine = engine
        self.context = context
    }

    func start() {
        guard setting == nil else { return }
        setting = store.publisher(\.showGreenButtonMenu)
            .sink { [weak self] on in
                on ? self?.installMonitor() : self?.removeMonitor()
            }
    }

    func stop() {
        setting = nil
        removeMonitor()
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] e in
            let isClick = e.type == .leftMouseDown
            if isClick { self?.dismiss() } else { self?.moved() }
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        restTimer?.invalidate()
        restTimer = nil
        dismiss()
        pendingWindow = nil
    }

    private var accessibilityStamp = Date.distantPast
    private var accessibilityCached = false

    private func accessibilityGranted() -> Bool {
        let now = Date()
        if now.timeIntervalSince(accessibilityStamp) > 1 {
            accessibilityCached = context.isGranted(.accessibility)
            accessibilityStamp = now
        }
        return accessibilityCached
    }

    private func moved() {
        let st = store
        guard st.showGreenButtonMenu, accessibilityGranted() else { dismiss(); return }
        let flags = NSEvent.modifierFlags
        if (st.greenButtonModifier == .control && flags.contains(.control)) || (st.greenButtonModifier == .command && flags.contains(.command)) {
            dismiss(); return
        }
        let loc = NSEvent.mouseLocation
        if let p = panel, p.isVisible {
            let keep = p.frame.insetBy(dx: -6, dy: -10).union(hoverButtonFrame.map { WindowEngine.fromAX($0).insetBy(dx: -4, dy: -4) } ?? .zero)
            if !keep.contains(loc) { dismiss() }
            return
        }
        if let bf = hoverButtonFrame {
            if WindowEngine.fromAX(bf).insetBy(dx: -2, dy: -2).contains(loc) { return }
            timer?.invalidate()
            hoverButtonFrame = nil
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

    private func hitTest() {
        let st = store
        guard monitor != nil, st.showGreenButtonMenu, accessibilityGranted(), panel?.isVisible != true else { return }
        let loc = NSEvent.mouseLocation
        guard WindowEngine.canHitTest(cocoaPoint: loc) else { timer?.invalidate(); hoverButtonFrame = nil; return }
        let axP = CGPoint(x: loc.x, y: (NSScreen.screens.first?.frame.height ?? 0) - loc.y)
        guard WindowEngine.mightHitWindow(at: axP, maxTopOffset: 44, maxLeftOffset: 120) else {
            timer?.invalidate(); hoverButtonFrame = nil; return
        }
        let sys = AXUIElementCreateSystemWide()
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(sys, Float(axP.x), Float(axP.y), &el) == .success, let e = el else { timer?.invalidate(); hoverButtonFrame = nil; return }
        var sub: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXSubroleAttribute as CFString, &sub)
        guard let sr = sub as? String, sr == kAXZoomButtonSubrole as String || sr == "AXFullScreenButton" else { timer?.invalidate(); hoverButtonFrame = nil; return }
        if hoverButtonFrame != nil && timer?.isValid == true { return }
        var win: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXWindowAttribute as CFString, &win)
        var pid: pid_t = 0; AXUIElementGetPid(e, &pid)
        pendingWindow = CFCast.element(win).map { ManagedWindow(element: $0, pid: pid) }
        hoverButtonFrame = ManagedWindow(element: e, pid: pid).frame
        timer?.invalidate()
        timer = MainThread.once(after: max(0, st.greenButtonDelay - Self.restDelay)) { [weak self] in self?.present() }
    }

    private func present() {
        guard let w = pendingWindow, let bf = hoverButtonFrame, let wf = w.frame else { return }
        guard let screen = engine.screen(containing: wf) else { return }
        let axis = WindowEngine.axis(of: screen)
        let cmds = store.commands(axis).filter { !$0.isHiddenFeature && ($0.kind == .divider || $0.inGreenButtonMenu) }
        guard !cmds.isEmpty else { return }
        let canRestore = engine.canRestore(w)
        let multi = NSScreen.screens.count > 1
        let view = GreenMenuView(commands: cmds, axis: axis, appearance: store.greenButtonAppearance, enabled: { c in
            switch c.special {
            case .nextDisplay, .previousDisplay: return multi
            case .restore: return canRestore
            default: return true
            }
        }) { [weak self, engine] cmd in
            self?.dismiss()
            if let failure = engine.perform(cmd, on: w), failure != .ignored { NSSound.beep() }
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let anchor = WindowEngine.fromAX(bf)
        let origin = CGPoint(x: anchor.midX - 26, y: anchor.minY - size.height - 1)
        let p = NSPanel.floating(
            frame: CGRect(origin: origin, size: size),
            content: host,
            level: .popUpMenu,
            collectionBehavior: []
        )
        p.orderFrontRegardless()
        panel = p
    }

    func dismiss() {
        timer?.invalidate(); hoverButtonFrame = nil
        restTimer?.invalidate(); restTimer = nil
        panel?.orderOut(nil); panel = nil
    }
}
