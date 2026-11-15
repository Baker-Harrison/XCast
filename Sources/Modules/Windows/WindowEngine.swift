import AppKit
import ApplicationServices

/// A window controlled through the Accessibility API.
struct ManagedWindow {
    let element: AXUIElement
    let pid: pid_t

    var frame: CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = attr(kAXPositionAttribute), let sv = attr(kAXSizeAttribute),
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID(),
              AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    func setFrame(_ r: CGRect) {
        var size = r.size, origin = r.origin
        // Size first, then position, then size again: handles windows clamped by the screen edge.
        if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) }
        if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) }
        if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) }
    }

    func attr(_ name: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &v) == .success ? v : nil
    }

    var isStandard: Bool {
        (attr(kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole as String
    }

    var bundleID: String? { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier }
    var appName: String? { NSRunningApplication(processIdentifier: pid)?.localizedName }
}

enum Accessibility {
    static var trusted: Bool { AXIsProcessTrusted() }
}

/// Why a command did nothing.
enum SnapFailure {
    case noPermission, noWindow, ignored, noOtherDisplay, nothingToRestore, wrongOrientation

    var message: String {
        switch self {
        case .noPermission: return "Grant Accessibility access to snap windows"
        case .noWindow: return "No window to snap"
        case .ignored: return "Window Snapping ignores this app"
        case .noOtherDisplay: return "There’s no other display"
        case .nothingToRestore: return "Nothing to restore"
        case .wrongOrientation: return "This command is for the other display orientation"
        }
    }
}

/// Geometry + window manipulation.
@MainActor
final class WindowEngine {
    static let shared = WindowEngine()
    private var originalSizes: [String: CGSize] = [:]       // keyed by window hash
    private var lastFrames: [String: CGRect] = [:]          // for Restore
    private var lastApplied: [String: CGRect] = [:]
    private var floating: Set<String> = []
    private var floatWindows: [String: ManagedWindow] = [:]
    private var floatTimer: Timer?

    // MARK: Windows

    /// The focused window of an app (the frontmost app when nil). Falls back to its first window.
    func focusedWindow(of app: NSRunningApplication? = nil) -> ManagedWindow? {
        guard Accessibility.trusted, let app = app ?? NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var w: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &w) == .success,
           let w, CFGetTypeID(w) == AXUIElementGetTypeID() {
            return ManagedWindow(element: w as! AXUIElement, pid: app.processIdentifier)
        }
        var windows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windows) == .success,
              let first = (windows as? [AXUIElement])?.first else { return nil }
        return ManagedWindow(element: first, pid: app.processIdentifier)
    }

    /// Whether an Accessibility hit test at this point (Cocoa coordinates) is safe and useful.
    ///
    /// The menu bar holds XCast's own icons. Asking Accessibility what's under the mouse there
    /// makes XCast query itself from the main thread, which can only answer once that query has
    /// timed out, so every hover or click on an XCast menu bar icon would freeze XCast and the
    /// click would be lost. Snapping never needs the menu bar or XCast's own windows, so skip them.
    static func canHitTest(cocoaPoint p: NSPoint) -> Bool {
        for screen in NSScreen.screens where screen.frame.contains(p) {
            let menuBar = max(NSStatusBar.system.thickness,
                              screen.frame.maxY - screen.visibleFrame.maxY,
                              screen.safeAreaInsets.top)
            if p.y >= screen.frame.maxY - menuBar { return false }
        }
        if NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(p) }) { return false }
        return true
    }

    func window(at point: CGPoint) -> ManagedWindow? {
        let sys = AXUIElementCreateSystemWide()
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(sys, Float(point.x), Float(point.y), &el) == .success, var cur = el else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(cur, &pid)
        for _ in 0..<12 {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(cur, kAXRoleAttribute as CFString, &role)
            if (role as? String) == kAXWindowRole as String { return ManagedWindow(element: cur, pid: pid) }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            cur = parent as! AXUIElement
        }
        return nil
    }

    func key(_ w: ManagedWindow) -> String { "\(w.pid)-\(CFHash(w.element))" }

    // MARK: Screens

    /// Convert an AppKit rect (origin bottom-left) into the AX/Quartz space (origin top-left of primary screen).
    static func toAX(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }
    static func fromAX(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    func screen(containing axRect: CGRect) -> NSScreen? {
        let r = WindowEngine.fromAX(axRect)
        var best: (NSScreen, CGFloat)?
        for s in NSScreen.screens {
            let i = s.frame.intersection(r)
            let a = i.isNull ? 0 : i.width * i.height
            if best == nil || a > best!.1 { best = (s, a) }
        }
        return best?.0 ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func axis(of screen: NSScreen?) -> Axis { screen.map { Grid.axis(of: $0.frame) } ?? .horizontal }

    /// Rectangle in AppKit coordinates covered by the grid segments on a screen's visible frame.
    func rect(for segments: [GridRect], on screen: NSScreen, applyPadding: Bool = true) -> CGRect {
        let st = Store.shared
        return Grid.layout(segments, in: screen.visibleFrame, axis: WindowEngine.axis(of: screen),
                           padding: applyPadding && st.paddingEnabled ? CGFloat(st.padding) : nil,
                           fitTightly: st.fitTightlyToScreenEdges)
    }

    // MARK: Commands

    /// Runs a command on a window (the frontmost app's focused window when nil). Returns why it did nothing, if it didn't.
    @discardableResult
    func perform(_ cmd: Command, on window: ManagedWindow? = nil) -> SnapFailure? {
        guard Accessibility.trusted else { return .noPermission }
        guard let w = window ?? focusedWindow(), let frame = w.frame, let sc = screen(containing: frame) else { return .noWindow }
        if Store.shared.isIgnored(w.bundleID) { return .ignored }
        switch cmd.kind {
        case .divider: return nil
        case .custom:
            guard !cmd.target.isEmpty else { return nil }
            remember(w, frame)
            let target = rect(for: cmd.target, on: sc)
            apply(w, WindowEngine.toAX(target))
        case .special:
            switch cmd.special {
            case .center: remember(w, frame); center(w, frame, sc)
            case .restore: return restore(w)
            case .nextDisplay: return moveToDisplay(w, frame, sc, step: 1)
            case .previousDisplay: return moveToDisplay(w, frame, sc, step: -1)
            case .stayOnTop: toggleStayOnTop(w)
            case .none: break
            }
        }
        return nil
    }

    /// Remembers the frame from before the first of a series of snaps. If the window is still where we last put it,
    /// the user has not moved it since, so the older frame stays the one to restore to.
    private func remember(_ w: ManagedWindow, _ f: CGRect) {
        let k = key(w)
        if let applied = lastApplied[k], lastFrames[k] != nil, Self.close(applied, f) { return }
        originalSizes[k] = f.size
        lastFrames[k] = f
    }
    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
    }
    /// Sets a frame and records what the window actually ended up as (apps may clamp the size).
    private func apply(_ w: ManagedWindow, _ r: CGRect) {
        w.setFrame(r)
        lastApplied[key(w)] = w.frame ?? r
    }

    func originalSize(for w: ManagedWindow) -> CGSize? { originalSizes[key(w)] }
    func canRestore(_ w: ManagedWindow) -> Bool { lastFrames[key(w)] != nil }
    func lastAppliedFrame(for w: ManagedWindow) -> CGRect? { lastApplied[key(w)] }
    /// True while the window still sits where a snap put it (so restoring its pre-snap size makes sense).
    func isAtSnappedFrame(_ w: ManagedWindow, _ f: CGRect) -> Bool {
        guard let a = lastApplied[key(w)] else { return false }
        return Self.close(a, f)
    }
    func forget(_ w: ManagedWindow) { originalSizes[key(w)] = nil; lastFrames[key(w)] = nil; lastApplied[key(w)] = nil }
    func noteOriginal(_ w: ManagedWindow, size: CGSize) { if originalSizes[key(w)] == nil { originalSizes[key(w)] = size } }

    private func restore(_ w: ManagedWindow) -> SnapFailure? {
        guard let f = lastFrames[key(w)] else { return .nothingToRestore }
        w.setFrame(f)
        lastFrames[key(w)] = nil; originalSizes[key(w)] = nil; lastApplied[key(w)] = nil
        return nil
    }

    private func center(_ w: ManagedWindow, _ f: CGRect, _ sc: NSScreen) {
        let vis = WindowEngine.toAX(sc.visibleFrame)
        let o = CGPoint(x: vis.midX - f.width / 2, y: vis.midY - f.height / 2)
        apply(w, CGRect(origin: o, size: f.size))
    }

    private func moveToDisplay(_ w: ManagedWindow, _ f: CGRect, _ sc: NSScreen, step: Int) -> SnapFailure? {
        let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
        guard screens.count > 1, let i = screens.firstIndex(of: sc) else { return .noOtherDisplay }
        let dst = screens[(i + step + screens.count) % screens.count]
        let src = WindowEngine.toAX(sc.visibleFrame), tgt = WindowEngine.toAX(dst.visibleFrame)
        // Keep the window's relative placement and scale it with the display.
        let nx = tgt.minX + (f.minX - src.minX) / src.width * tgt.width
        let ny = tgt.minY + (f.minY - src.minY) / src.height * tgt.height
        var nw = f.width / src.width * tgt.width, nh = f.height / src.height * tgt.height
        nw = min(nw, tgt.width); nh = min(nh, tgt.height)
        let x = min(max(nx, tgt.minX), tgt.maxX - nw), y = min(max(ny, tgt.minY), tgt.maxY - nh)
        apply(w, CGRect(x: x, y: y, width: nw, height: nh))
        return nil
    }

    private func toggleStayOnTop(_ w: ManagedWindow) {
        // Best-effort: raise the window and keep re-raising it via a lightweight timer.
        let k = key(w)
        if floating.contains(k) { floating.remove(k) } else { floating.insert(k) }
        if !floating.isEmpty { startFloatTimer(); AXUIElementPerformAction(w.element, kAXRaiseAction as CFString) }
        floatWindows[k] = w
    }
    private func startFloatTimer() {
        guard floatTimer == nil else { return }
        floatTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { WindowEngine.shared.raiseFloating() }
        }
        floatTimer?.tolerance = 0.3
    }
    private func raiseFloating() {
        for k in floating { if let w = floatWindows[k] { AXUIElementPerformAction(w.element, kAXRaiseAction as CFString) } }
        if floating.isEmpty { stopFloating() }
    }
    func isStayingOnTop(_ w: ManagedWindow) -> Bool { floating.contains(key(w)) }

    /// Stops keeping windows on top (module turned off).
    func stopFloating() {
        floatTimer?.invalidate(); floatTimer = nil
        floating.removeAll(); floatWindows.removeAll()
    }
}
