import AppKit
import XCastKit
import Combine

@MainActor
final class DragSnapper {
    private let store: Store
    private let engine: WindowEngine
    private let context: ModuleContext
    private var monitors: [Any] = []
    private let overlay: OverlayController

    private var window: ManagedWindow?
    private var startFrame: CGRect?
    private var dragging = false
    private var active: (cmd: Command, screen: NSScreen)?
    private var setting: AnyCancellable?
    private var lastDragHandled = Date.distantPast
    private var activationAreas: [(command: Command, screen: NSScreen, axis: Axis, rects: [CGRect])] = []
    private static let dragInterval: TimeInterval = 1.0 / 60

    init(store: Store, engine: WindowEngine, context: ModuleContext) {
        self.store = store
        self.engine = engine
        self.context = context
        overlay = OverlayController(store: store)
    }

    func start() {
        guard setting == nil else { return }
        setting = store.publisher(\.snapWindows)
            .sink { [weak self] on in
                on ? self?.installMonitor() : self?.removeMonitor()
            }
    }

    func stop() {
        setting = nil
        removeMonitor()
    }

    private func installMonitor() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            self?.handle(e)
        }) { monitors.append(m) }
    }

    private func removeMonitor() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
        overlay.hide()
        window = nil; startFrame = nil; dragging = false; active = nil
    }

    private func handle(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown: down()
        case .leftMouseDragged: drag()
        case .leftMouseUp: up()
        default: break
        }
    }

    private func down() {
        window = nil; startFrame = nil; dragging = false; active = nil; activationAreas = []
        guard store.snapWindows, context.isGranted(.accessibility) else { return }
        let p = NSEvent.mouseLocation
        guard WindowEngine.canHitTest(cocoaPoint: p) else { return }
        let axP = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
        guard WindowEngine.mightHitWindow(at: axP, maxTopOffset: 60) else { return }
        guard let w = engine.window(at: axP), w.isStandard, let f = w.frame else { return }
        if store.isIgnored(w.bundleID) { return }
        guard axP.y - f.minY < 60 else { return }
        window = w; startFrame = f
    }

    private func buildActivationAreas() {
        let st = store
        activationAreas = []
        for s in NSScreen.screens {
            let sAxis = WindowEngine.axis(of: s)
            for c in st.commands(sAxis) where c.kind == .custom && !c.activation.isEmpty && c.activationOff != true {
                activationAreas.append((c, s, sAxis, c.activation.map { activationRect($0, on: s) }))
            }
        }
    }

    private func drag() {
        guard let w = window, let start = startFrame else { return }
        let nowStamp = Date()
        guard nowStamp.timeIntervalSince(lastDragHandled) >= Self.dragInterval else { return }
        lastDragHandled = nowStamp
        if !dragging {
            guard let f = w.frame else { return }
            guard abs(f.minX - start.minX) > 2 || abs(f.minY - start.minY) > 2 else { return }
            dragging = true
            restoreSizeIfNeeded(w, frame: f)
            buildActivationAreas()
        }
        let loc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(loc) }) else { return }
        let st = store
        let axis = WindowEngine.axis(of: screen)

        var hit: Command?
        var activation: [NSScreen: [(CGRect, Bool)]] = [:]
        for area in activationAreas {
            for r in area.rects {
                let isHit = area.screen == screen && r.contains(loc)
                if isHit && area.axis == axis { hit = area.command }
                if st.highlightActivationAreas { activation[area.screen, default: []].append((r, isHit)) }
            }
        }
        var target: (NSScreen, CGRect)?
        if let h = hit {
            active = (h, screen)
            target = (screen, engine.rect(for: h.target, on: screen))
        } else { active = nil }
        overlay.show(activation: activation, target: target)
    }

    private func up() {
        defer { overlay.hide(); window = nil; startFrame = nil; dragging = false; active = nil }
        guard dragging, let w = window, let (cmd, _) = active else { return }
        MainThread.after(0.12) { [engine] in
            _ = engine.perform(cmd, on: w)
        }
    }

    private func activationRect(_ seg: GridRect, on screen: NSScreen) -> CGRect {
        let st = store
        let f = screen.frame
        let (cols, rows) = Grid.size(WindowEngine.axis(of: screen))
        let cw = f.width / CGFloat(cols), rh = f.height / CGFloat(rows)
        var r = CGRect(x: f.minX + CGFloat(seg.x) * cw, y: f.maxY - CGFloat(seg.y + seg.h) * rh,
                       width: CGFloat(seg.w) * cw, height: CGFloat(seg.h) * rh)
        let edge = CGFloat(st.activationAreaEdgeWidth)
        let scale = CGFloat(st.activationAreaScale)
        let onL = seg.x == 0, onR = seg.x + seg.w == cols, onB = seg.y + seg.h == rows, onT = seg.y == 0
        if onL || onR || onT || onB {
            if onL && seg.w == 1 { r.size.width = edge }
            if onR && seg.w == 1 { r.origin.x = f.maxX - edge; r.size.width = edge }
            if onT && seg.h == 1 { r.origin.y = f.maxY - edge; r.size.height = edge }
            if onB && seg.h == 1 { r.size.height = edge }
            if onL && onT || onR && onT || onL && onB || onR && onB {
                let s = max(edge * 3, 16)
                r = CGRect(x: onL ? f.minX : f.maxX - s, y: onB ? f.minY : f.maxY - s, width: s, height: s)
            }
        } else if scale != 1 {
            r = r.insetBy(dx: r.width * (1 - scale) / 2, dy: r.height * (1 - scale) / 2)
        }
        return r
    }

    private func restoreSizeIfNeeded(_ w: ManagedWindow, frame f: CGRect) {
        guard store.restoreToOriginalSize, let orig = engine.originalSize(for: w),
              abs(orig.width - f.width) > 2 || abs(orig.height - f.height) > 2 else { return }
        guard let sf = startFrame, engine.isAtSnappedFrame(w, sf) else { return }
        let loc = NSEvent.mouseLocation
        let axY = (NSScreen.screens.first?.frame.height ?? 0) - loc.y
        let rel = (loc.x - f.minX) / max(f.width, 1)
        let nx = loc.x - rel * orig.width
        w.setFrame(CGRect(x: nx, y: axY - min(axY - f.minY, 20), width: orig.width, height: orig.height))
        startFrame = w.frame
        engine.forget(w)
    }
}
