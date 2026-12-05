import AppKit
import Combine
import XCastKit

@MainActor
final class DragSnapper {
    private let store: Store, engine: WindowEngine, context: ModuleContext, overlay: OverlayController
    private var monitor: Any?, window: ManagedWindow?, startFrame: CGRect?, dragging = false
    private var active: (cmd: Command, screen: NSScreen)?, setting: AnyCancellable?, lastDragHandled = Date.distantPast
    private var activationAreas: [(command: Command, screen: NSScreen, axis: Axis, rects: [CGRect])] = []
    private static let dragInterval: TimeInterval = 1.0 / 60

    init(store: Store, engine: WindowEngine, context: ModuleContext) {
        self.store = store; self.engine = engine; self.context = context; overlay = OverlayController(store: store)
    }

    func start() {
        guard setting == nil else { return }
        setting = store.publisher(\.snapWindows).sink { [weak self] on in on ? self?.installMonitor() : self?.removeMonitor() }
    }

    func stop() { setting = nil; removeMonitor() }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
            switch e.type { case .leftMouseDown: self?.down(); case .leftMouseDragged: self?.drag(); case .leftMouseUp: self?.up(); default: break }
        }
    }

    private func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; overlay.hide(); resetDrag() }
    private func resetDrag() { window = nil; startFrame = nil; dragging = false; active = nil }

    private func down() {
        resetDrag(); activationAreas = []
        guard store.snapWindows, context.isGranted(.accessibility) else { return }
        let p = NSEvent.mouseLocation, axP = WindowEngine.axPoint(from: p)
        guard WindowEngine.canHitTest(cocoaPoint: p), WindowEngine.mightHitWindow(at: axP, maxTopOffset: 60),
              let w = engine.window(at: axP), w.isStandard, let f = w.frame, !store.isIgnored(w.bundleID), axP.y - f.minY < 60 else { return }
        window = w; startFrame = f
    }

    private func buildActivationAreas() {
        activationAreas = NSScreen.screens.flatMap { s in
            let axis = WindowEngine.axis(of: s)
            return store.commands(axis).filter { $0.kind == .custom && !$0.activation.isEmpty && $0.activationOff != true }
                .map { ($0, s, axis, $0.activation.map { activationRect($0, on: s) }) }
        }
    }

    private func drag() {
        guard let w = window, let start = startFrame else { return }
        let nowStamp = Date()
        guard nowStamp.timeIntervalSince(lastDragHandled) >= Self.dragInterval else { return }
        lastDragHandled = nowStamp
        if !dragging {
            guard let f = w.frame, abs(f.minX - start.minX) > 2 || abs(f.minY - start.minY) > 2 else { return }
            dragging = true; restoreSizeIfNeeded(w, frame: f); buildActivationAreas()
        }
        let loc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(loc) }) else { return }
        let axis = WindowEngine.axis(of: screen)
        var hit: Command?, activation: [NSScreen: [(CGRect, Bool)]] = [:]
        for area in activationAreas {
            for r in area.rects {
                let isHit = area.screen == screen && r.contains(loc)
                if isHit && area.axis == axis { hit = area.command }
                if store.highlightActivationAreas { activation[area.screen, default: []].append((r, isHit)) }
            }
        }
        let target: (NSScreen, CGRect)? = hit.map { active = ($0, screen); return (screen, engine.rect(for: $0.target, on: screen)) }
        if hit == nil { active = nil }
        overlay.show(activation: activation, target: target)
    }

    private func up() {
        defer { overlay.hide(); resetDrag() }
        guard dragging, let w = window, let (cmd, _) = active else { return }
        MainThread.after(0.12) { [engine] in _ = engine.perform(cmd, on: w) }
    }

    private func activationRect(_ seg: GridRect, on screen: NSScreen) -> CGRect {
        let f = screen.frame, (cols, rows) = Grid.size(WindowEngine.axis(of: screen))
        let cw = f.width / CGFloat(cols), rh = f.height / CGFloat(rows)
        var r = CGRect(x: f.minX + CGFloat(seg.x) * cw, y: f.maxY - CGFloat(seg.y + seg.h) * rh, width: CGFloat(seg.w) * cw, height: CGFloat(seg.h) * rh)
        let edge = CGFloat(store.activationAreaEdgeWidth), scale = CGFloat(store.activationAreaScale)
        let onL = seg.x == 0, onR = seg.x + seg.w == cols, onB = seg.y + seg.h == rows, onT = seg.y == 0
        if onL || onR || onT || onB {
            if onL && seg.w == 1 { r.size.width = edge }
            if onR && seg.w == 1 { r.origin.x = f.maxX - edge; r.size.width = edge }
            if onT && seg.h == 1 { r.origin.y = f.maxY - edge; r.size.height = edge }
            if onB && seg.h == 1 { r.size.height = edge }
            if (onL || onR) && (onT || onB) {
                let s = max(edge * 3, 16)
                r = CGRect(x: onL ? f.minX : f.maxX - s, y: onB ? f.minY : f.maxY - s, width: s, height: s)
            }
        } else if scale != 1 { r = r.insetBy(dx: r.width * (1 - scale) / 2, dy: r.height * (1 - scale) / 2) }
        return r
    }

    private func restoreSizeIfNeeded(_ w: ManagedWindow, frame f: CGRect) {
        guard store.restoreToOriginalSize, let orig = engine.originalSize(for: w),
              abs(orig.width - f.width) > 2 || abs(orig.height - f.height) > 2,
              let sf = startFrame, engine.isAtSnappedFrame(w, sf) else { return }
        let loc = NSEvent.mouseLocation, axY = WindowEngine.axPoint(from: loc).y
        let nx = loc.x - ((loc.x - f.minX) / max(f.width, 1)) * orig.width
        w.setFrame(CGRect(x: nx, y: axY - min(axY - f.minY, 20), width: orig.width, height: orig.height))
        startFrame = w.frame; engine.forget(w)
    }
}
