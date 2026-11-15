import AppKit
import Combine
import SwiftUI

/// Shows a commands popup when the pointer rests on a window's green (zoom) button.
@MainActor
final class GreenButtonMenu {
    static let shared = GreenButtonMenu()
    private var monitor: Any?
    private var panel: NSPanel?
    private var timer: Timer?
    private var hoverButtonFrame: CGRect?
    private var pendingWindow: ManagedWindow?
    /// Hit-testing asks the app under the pointer over Accessibility, so it only happens once the
    /// pointer has rested briefly, never on every mouse move.
    private var restTimer: Timer?
    private var lastMove = Date.distantPast
    private static let restDelay: TimeInterval = 0.08
    private var setting: AnyCancellable?

    /// Watching every mouse move costs energy, so the monitor only exists while the
    /// green button menu is turned on.
    func start() {
        guard setting == nil else { return }
        setting = Store.shared.$showGreenButtonMenu
            .removeDuplicates()
            .sink { [weak self] on in
                MainActor.assumeIsolated { on ? self?.installMonitor() : self?.removeMonitor() }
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
            MainActor.assumeIsolated {
                if isClick { self?.dismiss() } else { self?.moved() }
            }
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

    private func moved() {
        let st = Store.shared
        guard st.showGreenButtonMenu, Accessibility.trusted else { dismiss(); return }
        // Holding the chosen modifier lets the system menu through.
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
        // Leaving the button we're waiting on cancels its popup with plain geometry, no AX call.
        if let bf = hoverButtonFrame {
            if WindowEngine.fromAX(bf).insetBy(dx: -2, dy: -2).contains(loc) { return }
            timer?.invalidate()
            hoverButtonFrame = nil
        }
        lastMove = Date()
        if restTimer == nil { scheduleRestCheck(after: Self.restDelay) }
    }

    private func scheduleRestCheck(after delay: TimeInterval) {
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.restCheck() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        restTimer = t
    }

    private func restCheck() {
        restTimer = nil
        let still = Date().timeIntervalSince(lastMove)
        if still < Self.restDelay { scheduleRestCheck(after: Self.restDelay - still); return }
        hitTest()
    }

    private func hitTest() {
        let st = Store.shared
        guard monitor != nil, st.showGreenButtonMenu, Accessibility.trusted, panel?.isVisible != true else { return }
        let loc = NSEvent.mouseLocation
        guard WindowEngine.canHitTest(cocoaPoint: loc) else { timer?.invalidate(); hoverButtonFrame = nil; return }
        let axP = CGPoint(x: loc.x, y: (NSScreen.screens.first?.frame.height ?? 0) - loc.y)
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
        pendingWindow = win.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ManagedWindow(element: $0 as! AXUIElement, pid: pid) : nil }
        hoverButtonFrame = ManagedWindow(element: e, pid: pid).frame
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(0, st.greenButtonDelay - Self.restDelay), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.present() }
        }
    }

    private func present() {
        guard let w = pendingWindow, let bf = hoverButtonFrame, let wf = w.frame else { return }
        let engine = WindowEngine.shared
        guard let screen = engine.screen(containing: wf) else { return }
        let axis = WindowEngine.axis(of: screen)
        let cmds = Store.shared.commands(axis).filter { !$0.isHiddenFeature && ($0.kind == .divider || $0.inGreenButtonMenu) }
        guard !cmds.isEmpty else { return }
        let canRestore = engine.canRestore(w)
        let multi = NSScreen.screens.count > 1
        let view = GreenMenuView(commands: cmds, axis: axis, appearance: Store.shared.greenButtonAppearance, enabled: { c in
            switch c.special {
            case .nextDisplay, .previousDisplay: return multi
            case .restore: return canRestore
            default: return true
            }
        }) { [weak self] cmd in
            self?.dismiss()
            if let failure = engine.perform(cmd, on: w), failure != .ignored { NSSound.beep() }
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let anchor = WindowEngine.fromAX(bf)
        // The arrow notch sits 26pt from the panel's left edge, pointing at the button's centre.
        let origin = CGPoint(x: anchor.midX - 26, y: anchor.minY - size.height - 1)
        let p = NSPanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .popUpMenu
        p.contentView = host
        p.orderFrontRegardless()
        panel = p
    }

    func dismiss() {
        timer?.invalidate(); hoverButtonFrame = nil
        restTimer?.invalidate(); restTimer = nil
        panel?.orderOut(nil); panel = nil
    }
}

/// Dark popover with an arrow notch, shown under the green button.
struct PopoverShape: Shape {
    var arrowX: CGFloat = 26, arrowH: CGFloat = 8, radius: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        let body = CGRect(x: r.minX, y: r.minY + arrowH, width: r.width, height: r.height - arrowH)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: radius, height: radius))
        p.move(to: CGPoint(x: arrowX - 8, y: body.minY + 0.5))
        p.addLine(to: CGPoint(x: arrowX, y: r.minY))
        p.addLine(to: CGPoint(x: arrowX + 8, y: body.minY + 0.5))
        p.closeSubpath()
        return p
    }
}

struct GreenMenuView: View {
    let commands: [Command]
    let axis: Axis
    let appearance: GreenButtonAppearance
    let enabled: (Command) -> Bool
    let pick: (Command) -> Void

    var body: some View {
        Group {
            switch appearance {
            case .horizontal: HStack(spacing: 2) { items }.padding(.horizontal, 8).padding(.vertical, 6)
            default: VStack(alignment: .leading, spacing: 0) { items }.padding(.vertical, 8).padding(.horizontal, 6).frame(width: appearance == .standard ? 170 : nil)
            }
        }
        .padding(.top, 8)
        .background(PopoverShape().fill(Color(white: 0.155)))
        .overlay(PopoverShape().stroke(Color(white: 0.32), lineWidth: 0.5))
        .padding(1)
    }

    @ViewBuilder var items: some View {
        ForEach(commands) { c in
            if c.kind == .divider {
                if appearance == .horizontal { Rectangle().fill(Color(white: 0.3)).frame(width: 1, height: 18).padding(.horizontal, 3) }
                else { Rectangle().fill(Color(white: 0.3)).frame(height: 1).padding(.horizontal, 9).padding(.vertical, 5) }
            } else {
                GreenMenuRow(cmd: c, axis: axis, appearance: appearance, enabled: enabled(c)) { pick(c) }
            }
        }
    }
}

struct GreenMenuRow: View {
    let cmd: Command, axis: Axis, appearance: GreenButtonAppearance, enabled: Bool, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: { if enabled { action() } }) {
            HStack(spacing: 8) {
                Image(nsImage: CommandIcon.popoverImage(for: cmd, axis: axis, enabled: enabled))
                if appearance == .standard {
                    Text(cmd.name).font(.system(size: 14)).foregroundColor(Color.white.opacity(enabled ? 1 : 0.35))
                    Spacer(minLength: 8)
                }
            }
            .padding(.horizontal, 9).frame(height: appearance == .compact ? 24 : 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover && enabled ? Color.white.opacity(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(cmd.name)
    }
}
