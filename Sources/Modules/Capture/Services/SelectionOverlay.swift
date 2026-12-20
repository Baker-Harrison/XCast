import AppKit
import XCastKit

enum SelectionResult {
    case area(screen: NSScreen, rect: CGRect), window(info: WindowInfo, screen: NSScreen), fullscreen(screen: NSScreen)
    var screen: NSScreen { switch self { case .area(let s, _), .window(_, let s), .fullscreen(let s): s } }
    var localRect: CGRect { switch self { case .area(_, let r): r; case .fullscreen(let s): CGRect(origin: .zero, size: s.frame.size); case .window(let i, let s): s.localRect(fromCGGlobal: i.frame) } }
}

struct SelectionOutcome { let result: SelectionResult, snapshot: CGImage? }

@MainActor
final class SelectionController {
    enum Mode { case area, window }
    unowned let services: CaptureServices
    let allowWindow: Bool, windowList: [WindowInfo]
    var mode: Mode, snapshots: [CGDirectDisplayID: CGImage] = [:], panels: [NSPanel] = []
    private var continuation: CheckedContinuation<Void, Never>?, outcome: SelectionOutcome?, monitors: [Any] = [], staleFlags: NSEvent.ModifierFlags = []
    var activeScreen: NSScreen?, dragStart: CGPoint?, selection: CGRect?, mouse: CGPoint = .zero, mouseScreen: NSScreen?, hovered: WindowInfo?, spaceHeld = false, lastDrag: CGPoint?, shiftHeld = false, optionHeld = false

    init(services: CaptureServices, allowWindow: Bool, startInWindowMode: Bool) {
        self.services = services; self.allowWindow = allowWindow; mode = startInWindowMode ? .window : .area; windowList = services.screenCapture.onScreenWindows()
    }

    static func select(services: CaptureServices, allowWindow: Bool, windowMode: Bool = false) async -> SelectionOutcome? {
        guard services.activeSelection == nil else { return nil }
        let c = SelectionController(services: services, allowWindow: allowWindow, startInWindowMode: windowMode)
        services.activeSelection = c; services.screenCapture.prefetchShareable()
        if services.config.freezeScreen || services.config.showMagnifier {
            for t in NSScreen.screens.map(\.displayID).map({ id in Task { (id, try? await services.screenCapture.captureDisplay(id, showCursor: false)) } }) {
                let (id, image) = await t.value; if let image { c.snapshots[id] = image }
            }
            services.screenCapture.prefetchShareable()
        }
        await withCheckedContinuation { c.continuation = $0; c.show() }; return c.outcome
    }

    private func show() {
        let loc = NSEvent.mouseLocation
        for s in NSScreen.screens {
            let p = NSPanel.floating(frame: s.frame, content: SelectionView(screen: s, controller: self), level: .screenSaver, collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary], hasShadow: false, isCaptureChrome: true)
            p.setFrame(s.frame, display: false); p.acceptsMouseMovedEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.orderFrontRegardless(); panels.append(p)
        }
        staleFlags = NSEvent.modifierFlags.intersection([.shift, .option]); mouseScreen = NSScreen.underCursor
        if let s = mouseScreen { mouse = CGPoint(x: loc.x - s.frame.minX, y: s.frame.maxY - loc.y) }
        updateHover(); BackgroundCursor.allow(true); NSCursor.crosshair.set(); redraw()
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.handleEvent(e) == true ? nil : e }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in _ = self?.handleEvent(e) }) { monitors.append(m) }
    }

    private func handleEvent(_ e: NSEvent) -> Bool {
        switch e.type {
        case .flagsChanged: flagsChanged(e); return false
        case .keyUp: if e.keyCode == 49 { spaceHeld = false }; return false
        case .keyDown:
            switch Int(e.keyCode) {
            case 53: finish(nil); return true
            case 36, 76: if let s = mouseScreen ?? NSScreen.underCursor { finish(.fullscreen(screen: s)) }; return true
            case 49:
                if dragStart != nil, selection != nil { spaceHeld = true } else if allowWindow { mode = mode == .area ? .window : .area; updateHover(); redraw() }
                return true
            default: return false
            }
        default: return false
        }
    }

    func redraw(only screen: NSScreen? = nil) { for p in panels { if let v = p.contentView as? SelectionView, screen == nil || v.screen == screen { v.needsDisplay = true } } }

    func finish(_ r: SelectionResult?) {
        let snap = r.flatMap { snapshots[$0.screen.displayID] }; if r == nil { services.screenCapture.clearPrefetch() }
        monitors.forEach(NSEvent.removeMonitor); monitors.removeAll(); panels.forEach { $0.orderOut(nil) }; panels.removeAll()
        NSCursor.arrow.set(); BackgroundCursor.allow(false); services.activeSelection = nil
        outcome = r.map { SelectionOutcome(result: $0, snapshot: snap) }; let done = continuation; continuation = nil; done?.resume()
    }

    func mouseMoved(_ p: CGPoint, screen: NSScreen) {
        let prev = mouseScreen; mouse = p; mouseScreen = screen; if mode == .window { updateHover() }
        NSCursor.crosshair.set(); if prev != screen { redraw(only: prev) }; redraw(only: screen)
    }
    func updateHover() { guard let s = mouseScreen else { return }; let g = s.cgGlobalRect(fromLocal: CGRect(origin: mouse, size: .zero)).origin; hovered = windowList.first { $0.frame.contains(g) } }
    func mouseDown(_ p: CGPoint, screen: NSScreen) { mouse = p; mouseScreen = screen; guard mode == .area else { return }; activeScreen = screen; dragStart = p; selection = nil; lastDrag = p }

    func mouseDragged(_ p: CGPoint, screen: NSScreen) {
        guard mode == .area, let start = dragStart, let s = activeScreen else { return }
        let b = CGRect(origin: .zero, size: s.frame.size), cp = CGPoint(x: min(max(p.x, 0), b.width), y: min(max(p.y, 0), b.height))
        mouse = cp; mouseScreen = s
        if spaceHeld, var sel = selection, let last = lastDrag {
            sel.origin.x = min(max(0, sel.origin.x + cp.x - last.x), b.width - sel.width); sel.origin.y = min(max(0, sel.origin.y + cp.y - last.y), b.height - sel.height)
            selection = sel; dragStart = CGPoint(x: start.x + cp.x - last.x, y: start.y + cp.y - last.y)
        } else {
            var dx = cp.x - start.x, dy = cp.y - start.y
            if shiftHeld { let m = max(abs(dx), abs(dy)); dx = dx < 0 ? -m : m; dy = dy < 0 ? -m : m }
            let r = optionHeld ? CGRect(x: start.x - abs(dx), y: start.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2) : CGRect(x: min(start.x, start.x + dx), y: min(start.y, start.y + dy), width: abs(dx), height: abs(dy))
            selection = r.intersection(b).integral
        }
        lastDrag = cp; redraw(only: s)
    }

    func mouseUp(_ p: CGPoint, screen: NSScreen) {
        if mode == .window {
            if let h = hovered {
                let target = NSScreen.screens.max { a, b in
                    let ar = a.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: a.frame.size)).intersection(h.frame), br = b.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: b.frame.size)).intersection(h.frame)
                    return (ar.isNull ? 0 : ar.width * ar.height) < (br.isNull ? 0 : br.width * br.height)
                } ?? screen
                finish(.window(info: h, screen: target))
            } else { finish(.fullscreen(screen: screen)) }
            return
        }
        guard let s = activeScreen else { return }
        if let sel = selection, sel.width >= 4, sel.height >= 4 { finish(.area(screen: s, rect: sel)) } else { dragStart = nil; selection = nil; redraw(only: s) }
    }

    func flagsChanged(_ e: NSEvent) {
        let f = e.modifierFlags; staleFlags.formIntersection(f)
        shiftHeld = f.contains(.shift) && !staleFlags.contains(.shift); optionHeld = f.contains(.option) && !staleFlags.contains(.option)
    }
}

private final class SelectionView: NSView {
    let screen: NSScreen; unowned let c: SelectionController
    init(screen: NSScreen, controller: SelectionController) {
        self.screen = screen; c = controller; super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    private func pt(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { c.mouseMoved(pt(e), screen: screen) }
    override func mouseDown(with e: NSEvent) { c.flagsChanged(e); c.mouseDown(pt(e), screen: screen) }
    override func mouseDragged(with e: NSEvent) { c.flagsChanged(e); c.mouseDragged(pt(e), screen: screen) }
    override func mouseUp(with e: NSEvent) { c.mouseUp(pt(e), screen: screen) }
    override func rightMouseDown(with event: NSEvent) { c.finish(nil) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.004).cgColor); ctx.fill(bounds)
        let snap = c.snapshots[screen.displayID], m = c.mouse
        if c.services.config.freezeScreen, let snap { drawFlipped(ctx, snap, in: bounds) }
        if c.mode == .window, let h = c.hovered { ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.25).cgColor); ctx.fill(screen.localRect(fromCGGlobal: h.frame)) }
        let sel = (c.mode == .area && c.activeScreen == screen) ? c.selection : nil
        if let sel {
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor); ctx.addRect(bounds); ctx.addRect(sel); ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor); ctx.setLineWidth(1); ctx.stroke(sel)
        }
        guard c.mouseScreen == screen, c.mode == .area else { return }
        if c.services.config.showCrosshair, sel == nil {
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.6).cgColor)
            ctx.fill(CGRect(x: 0, y: m.y, width: bounds.width, height: 1)); ctx.fill(CGRect(x: m.x, y: 0, width: 1, height: bounds.height))
        }
        let sh = NSShadow(); sh.shadowColor = .black; sh.shadowBlurRadius = 2
        let txt = NSAttributedString(string: "\(max(0, Int(sel?.width ?? m.x)))\n\(max(0, Int(sel?.height ?? m.y)))", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white, .shadow: sh])
        let sz = txt.size()
        txt.draw(at: CGPoint(x: m.x + 12 + sz.width > bounds.width - 4 ? m.x - 16 - sz.width : m.x + 12, y: m.y + 10 + sz.height > bounds.height - 4 ? m.y - 16 - sz.height : m.y + 10))
        if c.services.config.showMagnifier, let snap {
            let side: CGFloat = 128, box = CGRect(x: m.x + 24 + side > bounds.width ? m.x - 24 - side : m.x + 24, y: m.y + 44 + side > bounds.height ? m.y - 24 - side : m.y + 44, width: side, height: side)
            let scale = CGFloat(snap.width) / bounds.width, px = (m.x * scale).rounded(.down), py = (m.y * scale).rounded(.down), rr = CGPath(roundedRect: box, cornerWidth: 14, cornerHeight: 14, transform: nil)
            ctx.saveGState(); ctx.addPath(rr); ctx.clip(); ctx.setFillColor(NSColor.black.cgColor); ctx.fill(box)
            if let crop = snap.cropping(to: CGRect(x: px - 7, y: py - 7, width: 15, height: 15)) { ctx.interpolationQuality = .none; drawFlipped(ctx, crop, in: box) }
            let cell = side / 15; ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(1.5); ctx.stroke(CGRect(x: box.minX + 7 * cell, y: box.minY + 7 * cell, width: cell, height: cell))
            var hex = ""
            if let p1 = snap.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)), let pctx = makeContext(width: 1, height: 1) {
                pctx.draw(p1, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                if let d = pctx.data?.assumingMemoryBound(to: UInt8.self) { hex = String(format: "  #%02X%02X%02X", d[0], d[1], d[2]) }
            }
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor); ctx.fill(CGRect(x: box.minX, y: box.maxY - 16, width: side, height: 16))
            NSAttributedString(string: "\(Int(m.x)), \(Int(m.y))\(hex)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.white]).draw(at: CGPoint(x: box.minX + 6, y: box.maxY - 15))
            ctx.restoreGState(); ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.6).cgColor); ctx.setLineWidth(1); ctx.addPath(rr); ctx.strokePath()
        }
    }
}
