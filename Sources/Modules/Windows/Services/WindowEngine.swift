import AppKit
import ApplicationServices
import XCastCore
import XCastKit

struct ManagedWindow {
    let element: AXUIElement, pid: pid_t

    var frame: CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = CFCast.axValue(attr(kAXPositionAttribute)), let sv = CFCast.axValue(attr(kAXSizeAttribute)),
              AXValueGetValue(pv, .cgPoint, &p), AXValueGetValue(sv, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    @discardableResult func setFrame(_ r: CGRect) -> Bool {
        var accepted = false
        var size = r.size, origin = r.origin
        if let v = AXValueCreate(.cgSize, &size) { accepted = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) == .success || accepted }
        if let v = AXValueCreate(.cgPoint, &origin) { accepted = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) == .success || accepted }
        if let v = AXValueCreate(.cgSize, &size) { accepted = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) == .success || accepted }
        return accepted
    }

    func attr(_ name: String) -> AnyObject? {
        var v: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &v) == .success ? v : nil
    }

    var isStandard: Bool { (attr(kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole as String }
    var bundleID: String? { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier }
    var appName: String? { NSRunningApplication(processIdentifier: pid)?.localizedName }
}

enum SnapFailure: Error {
    case rejected, constrained, noPermission, noWindow, ignored, noOtherDisplay, nothingToRestore, wrongOrientation
    var message: String {
        switch self {
        case .rejected: "The window did not accept the change"
        case .constrained: "The app limited the window size or position"
        case .noPermission: "Grant Accessibility access to snap windows"
        case .noWindow: "No window to snap"
        case .ignored: "Window Snapping ignores this app"
        case .noOtherDisplay: "There’s no other display"
        case .nothingToRestore: "Nothing to restore"
        case .wrongOrientation: "This command is for the other display orientation"
        }
    }
}

@MainActor
final class WindowEngine {
    private static let trackingCap = 64
    private let store: Store, context: ModuleContext
    private var originalSizes: [String: CGSize] = [:], lastFrames: [String: CGRect] = [:], lastApplied: [String: CGRect] = [:]
    private var trackedOrder: [String] = []
    private var terminateObserver: NSObjectProtocol?

    init(store: Store, context: ModuleContext) { self.store = store; self.context = context }

    func start() {
        guard terminateObserver == nil else { return }
        terminateObserver = MainThread.observe(
            NSWorkspace.didTerminateApplicationNotification, in: NSWorkspace.shared.notificationCenter,
            extract: { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier }
        ) { [weak self] pid in if let pid { self?.prune(pid: pid) } }
    }

    func stop() {
        if let terminateObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminateObserver) }
        terminateObserver = nil
    }

    func focusedWindow(of app: NSRunningApplication? = nil) -> ManagedWindow? {
        guard context.isGranted(.accessibility), let app = app ?? NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &ref) == .success, let win = CFCast.element(ref) {
            return ManagedWindow(element: win, pid: app.processIdentifier)
        }
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &ref) == .success,
              let first = (ref as? [AXUIElement])?.first else { return nil }
        return ManagedWindow(element: first, pid: app.processIdentifier)
    }

    static func canHitTest(cocoaPoint p: NSPoint) -> Bool {
        for screen in NSScreen.screens where screen.frame.contains(p) {
            let menuBar = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
            if p.y >= screen.frame.maxY - menuBar { return false }
        }
        return !NSApp.windows.contains { $0.isVisible && $0.frame.contains(p) }
    }

    static func mightHitWindow(at axPoint: CGPoint, maxTopOffset: CGFloat, maxLeftOffset: CGFloat? = nil) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return true }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        return list.contains { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPid,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.contains(axPoint), axPoint.y - bounds.minY < maxTopOffset else { return false }
            return maxLeftOffset.map { axPoint.x - bounds.minX < $0 } ?? true
        }
    }

    func window(at point: CGPoint) -> ManagedWindow? {
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &el) == .success, var cur = el else { return nil }
        var pid: pid_t = 0; AXUIElementGetPid(cur, &pid)
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(cur, kAXWindowAttribute as CFString, &ref) == .success, let w = CFCast.element(ref) { return ManagedWindow(element: w, pid: pid) }
        for _ in 0..<12 {
            var role: CFTypeRef?; AXUIElementCopyAttributeValue(cur, kAXRoleAttribute as CFString, &role)
            if (role as? String) == kAXWindowRole as String { return ManagedWindow(element: cur, pid: pid) }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parent) == .success, let next = CFCast.element(parent) else { return nil }
            cur = next
        }
        return nil
    }

    func key(_ w: ManagedWindow) -> String { "\(w.pid)-\(CFHash(w.element))" }
    private static func flipY(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - r.maxY, width: r.width, height: r.height) }
    static func axPoint(from p: NSPoint) -> CGPoint { CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y) }
    static func toAX(_ r: CGRect) -> CGRect { flipY(r) }
    static func fromAX(_ r: CGRect) -> CGRect { flipY(r) }
    static func axis(of screen: NSScreen?) -> Axis { screen.map { Grid.axis(of: $0.frame) } ?? .horizontal }

    func screen(containing axRect: CGRect) -> NSScreen? {
        let r = WindowEngine.fromAX(axRect)
        return NSScreen.screens.max { a, b in
            let ia = a.frame.intersection(r), ib = b.frame.intersection(r)
            return (ia.isNull ? 0 : ia.width * ia.height) < (ib.isNull ? 0 : ib.width * ib.height)
        } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func rect(for segments: [GridRect], on screen: NSScreen, applyPadding: Bool = true) -> CGRect {
        Grid.layout(segments, in: screen.visibleFrame, axis: WindowEngine.axis(of: screen),
                    padding: applyPadding && store.paddingEnabled ? CGFloat(store.padding) : nil, fitTightly: store.fitTightlyToScreenEdges)
    }

    private func withTarget(_ window: ManagedWindow?, _ body: (ManagedWindow, CGRect, NSScreen) -> SnapFailure?) -> SnapFailure? {
        guard context.isGranted(.accessibility) else { return .noPermission }
        guard let w = window ?? focusedWindow(), let frame = w.frame, let sc = screen(containing: frame) else { return .noWindow }
        return store.isIgnored(w.bundleID) ? .ignored : body(w, frame, sc)
    }

    @discardableResult
    func perform(_ cmd: Command, on window: ManagedWindow? = nil) -> SnapFailure? {
        withTarget(window) { w, frame, sc in
            switch cmd.kind {
            case .divider: return nil
            case .custom:
                guard !cmd.target.isEmpty else { return nil }
                return apply(w, WindowEngine.toAX(rect(for: cmd.target, on: sc)), from: frame)
            case .special:
                switch cmd.special {
                case .center: return center(w, frame, sc)
                case .restore: return restore(w)
                case .nextDisplay: return moveToDisplay(w, frame, sc, step: 1)
                case .previousDisplay: return moveToDisplay(w, frame, sc, step: -1)
                case .stayOnTop, .none: return nil
                }
            }
        }
    }

    func place(_ position: WindowPosition, on window: ManagedWindow? = nil) -> SnapFailure? {
        withTarget(window) { w, frame, sc in
            return apply(w, position.frame(in: WindowEngine.toAX(sc.visibleFrame), current: frame), from: frame)
        }
    }

    private func touch(_ k: String) {
        trackedOrder.removeAll { $0 == k }; trackedOrder.append(k)
        while trackedOrder.count > Self.trackingCap { clearTracking(trackedOrder.removeFirst()) }
    }

    private func clearTracking(_ k: String) { originalSizes[k] = nil; lastFrames[k] = nil; lastApplied[k] = nil }

    private func prune(pid: pid_t) {
        let prefix = "\(pid)-"
        trackedOrder.removeAll { k in guard k.hasPrefix(prefix) else { return false }; clearTracking(k); return true }
    }

    private func remember(_ w: ManagedWindow, _ f: CGRect) {
        let k = key(w)
        if let applied = lastApplied[k], lastFrames[k] != nil, Self.close(applied, f) { return }
        originalSizes[k] = f.size; lastFrames[k] = f; touch(k)
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
    }

    static func outcome(from before: CGRect, requested: CGRect, actual: CGRect?) -> SnapFailure? {
        guard let actual else { return .rejected }
        if close(actual, requested) { return nil }
        return actual == before ? .rejected : .constrained
    }

    private func apply(_ w: ManagedWindow, _ target: CGRect, from before: CGRect) -> SnapFailure? {
        guard !Self.close(before, target) else { return nil }
        guard w.setFrame(target), let actual = w.frame else { return .rejected }
        if actual != before {
            remember(w, before)
            lastApplied[key(w)] = actual
        }
        return Self.outcome(from: before, requested: target, actual: actual)
    }
    func originalSize(for w: ManagedWindow) -> CGSize? { originalSizes[key(w)] }
    func canRestore(_ w: ManagedWindow) -> Bool { lastFrames[key(w)] != nil }
    func isAtSnappedFrame(_ w: ManagedWindow, _ f: CGRect) -> Bool { lastApplied[key(w)].map { Self.close($0, f) } ?? false }
    func forget(_ w: ManagedWindow) { let k = key(w); clearTracking(k); trackedOrder.removeAll { $0 == k } }

    private func restore(_ w: ManagedWindow) -> SnapFailure? {
        guard let f = lastFrames[key(w)] else { return .nothingToRestore }
        guard let before = w.frame else { return .noWindow }
        if let failure = apply(w, f, from: before) { return failure }
        forget(w)
        return nil
    }

    private func center(_ w: ManagedWindow, _ f: CGRect, _ sc: NSScreen) -> SnapFailure? {
        let vis = WindowEngine.toAX(sc.visibleFrame)
        return apply(w, CGRect(origin: CGPoint(x: vis.midX - f.width / 2, y: vis.midY - f.height / 2), size: f.size), from: f)
    }

    private func moveToDisplay(_ w: ManagedWindow, _ f: CGRect, _ sc: NSScreen, step: Int) -> SnapFailure? {
        let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
        guard screens.count > 1, let i = screens.firstIndex(of: sc) else { return .noOtherDisplay }
        let dst = screens[(i + step + screens.count) % screens.count]
        let src = WindowEngine.toAX(sc.visibleFrame), tgt = WindowEngine.toAX(dst.visibleFrame)
        let nw = min(f.width / src.width * tgt.width, tgt.width), nh = min(f.height / src.height * tgt.height, tgt.height)
        let nx = tgt.minX + (f.minX - src.minX) / src.width * tgt.width, ny = tgt.minY + (f.minY - src.minY) / src.height * tgt.height
        return apply(w, CGRect(x: min(max(nx, tgt.minX), tgt.maxX - nw), y: min(max(ny, tgt.minY), tgt.maxY - nh), width: nw, height: nh), from: f)
    }
}
