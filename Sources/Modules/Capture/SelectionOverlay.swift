import AppKit
import XCastKit

enum SelectionPurpose {
    case screenshot, recording, ocr, scrolling, timer

    var hint: String {
        switch self {
        case .screenshot: return "Drag to capture · Space: window mode · Enter: fullscreen · Esc: cancel"
        case .recording: return "Drag to select recording area · Space: window · Enter: fullscreen"
        case .ocr: return "Drag over text to recognize"
        case .scrolling: return "Drag to select the scrolling region"
        case .timer: return "Drag to select area for self-timer · Enter: fullscreen"
        }
    }
}

enum SelectionResult {
    case area(screen: NSScreen, rect: CGRect) // screen-local, top-left origin, points
    case window(info: WindowInfo, screen: NSScreen)
    case fullscreen(screen: NSScreen)

    var screen: NSScreen {
        switch self {
        case .area(let s, _), .window(_, let s), .fullscreen(let s): return s
        }
    }
}

struct SelectionOutcome {
    let result: SelectionResult
    let snapshot: CGImage? // frozen image of the screen involved
}

@MainActor
final class SelectionController {
    static var active: SelectionController?

    enum Mode { case area, window }

    let purpose: SelectionPurpose
    var mode: Mode
    let allowWindow: Bool
    var snapshots: [CGDirectDisplayID: CGImage] = [:]
    var windows: [SelectionWindow] = []
    let windowList: [WindowInfo]
    private var continuation: CheckedContinuation<SelectionOutcome?, Never>?

    // state
    var activeScreen: NSScreen?
    var dragStart: CGPoint?
    var selection: CGRect?
    var mouse: CGPoint = .zero
    var mouseScreen: NSScreen?
    var hovered: WindowInfo?
    var spaceHeld = false
    var lastDrag: CGPoint?
    var shiftHeld = false
    var optionHeld = false
    /// Modifiers already down when the overlay opened (the ⇧ of ⇧⌘4). They only count once
    /// released and pressed again, so a lingering ⇧ can't turn the selection into a square.
    private var staleFlags: NSEvent.ModifierFlags = []

    init(purpose: SelectionPurpose, startInWindowMode: Bool) {
        self.purpose = purpose
        self.mode = startInWindowMode ? .window : .area
        self.allowWindow = purpose == .screenshot || purpose == .recording || purpose == .ocr
        self.windowList = ScreenCapture.onScreenWindows()
    }

    static func select(purpose: SelectionPurpose, windowMode: Bool = false) async -> SelectionOutcome? {
        if active != nil { return nil }
        let c = SelectionController(purpose: purpose, startInWindowMode: windowMode)
        active = c
        // The window-server query the capture needs runs while the user is still selecting.
        ScreenCapture.prefetchShareable()
        // Snapshots are only needed to freeze the screen or feed the magnifier; all displays at once.
        if Prefs.freezeScreen || Prefs.showMagnifier {
            let ids = NSScreen.screens.map(\.displayID)
            let shots = await withTaskGroup(of: (CGDirectDisplayID, CGImage?).self) { group in
                for id in ids {
                    group.addTask { @MainActor in (id, try? await ScreenCapture.captureDisplay(id, showCursor: false)) }
                }
                var out: [CGDirectDisplayID: CGImage] = [:]
                for await (id, img) in group { if let img { out[id] = img } }
                return out
            }
            c.snapshots = shots
            ScreenCapture.prefetchShareable()
        }
        return await withCheckedContinuation { cont in
            c.continuation = cont
            c.show()
        }
    }

    private func show() {
        let mouseLoc = NSEvent.mouseLocation
        for s in NSScreen.screens {
            let w = SelectionWindow(screen: s, controller: self)
            windows.append(w)
            w.orderFrontRegardless()
        }
        // The overlay is a non-activating panel: the app being captured keeps focus, so its
        // menus, hover states and active-window look are still there when the image is taken.
        let keyWin = windows.first { NSMouseInRect(mouseLoc, $0.frame, false) } ?? windows.first
        keyWin?.makeKeyAndOrderFront(nil)
        keyWin?.makeFirstResponder(keyWin?.contentView)
        staleFlags = NSEvent.modifierFlags.intersection([.shift, .option])
        mouseScreen = NSScreen.under(mouseLoc)
        if let s = mouseScreen {
            mouse = CGPoint(x: mouseLoc.x - s.frame.minX, y: s.frame.maxY - mouseLoc.y)
        }
        updateHover()
        BackgroundCursor.allow(true)
        NSCursor.crosshair.set()
        redraw()
    }

    func redraw() { windows.forEach { ($0.contentView as? SelectionView)?.update() } }

    func finish(_ r: SelectionResult?) {
        let snap = r.flatMap { snapshots[$0.screen.displayID] }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        NSCursor.arrow.set()
        BackgroundCursor.allow(false)
        SelectionController.active = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: r.map { SelectionOutcome(result: $0, snapshot: snap) })
    }

    // MARK: events (points are screen-local, top-left origin)

    func mouseMoved(_ p: CGPoint, screen: NSScreen) {
        mouse = p
        mouseScreen = screen
        if mode == .window { updateHover() }
        NSCursor.crosshair.set()
        redraw()
    }

    func updateHover() {
        guard let s = mouseScreen else { return }
        let g = s.cgGlobalRect(fromLocal: CGRect(origin: mouse, size: .zero)).origin
        hovered = windowList.first { $0.frame.contains(g) }
    }

    func mouseDown(_ p: CGPoint, screen: NSScreen) {
        mouse = p
        mouseScreen = screen
        if mode == .window { return }
        activeScreen = screen
        dragStart = p
        selection = nil
        lastDrag = p
    }

    func mouseDragged(_ p: CGPoint, screen: NSScreen) {
        guard mode == .area, let start = dragStart, let s = activeScreen else { return }
        let b = CGRect(origin: .zero, size: s.frame.size)
        let cp = CGPoint(x: min(max(p.x, 0), b.width), y: min(max(p.y, 0), b.height))
        mouse = cp
        mouseScreen = s
        if spaceHeld, var sel = selection, let last = lastDrag {
            sel.origin.x += cp.x - last.x
            sel.origin.y += cp.y - last.y
            sel.origin.x = min(max(0, sel.origin.x), b.width - sel.width)
            sel.origin.y = min(max(0, sel.origin.y), b.height - sel.height)
            selection = sel
            dragStart = CGPoint(x: start.x + cp.x - last.x, y: start.y + cp.y - last.y)
        } else {
            var dx = cp.x - start.x, dy = cp.y - start.y
            if shiftHeld {
                let m = max(abs(dx), abs(dy))
                dx = dx < 0 ? -m : m
                dy = dy < 0 ? -m : m
            }
            var r: CGRect
            if optionHeld {
                r = CGRect(x: start.x - abs(dx), y: start.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2)
            } else {
                r = CGRect(x: min(start.x, start.x + dx), y: min(start.y, start.y + dy), width: abs(dx), height: abs(dy))
            }
            selection = r.intersection(b).integral
        }
        lastDrag = cp
        redraw()
    }

    func mouseUp(_ p: CGPoint, screen: NSScreen) {
        if mode == .window {
            if let h = hovered {
                let s = screenFor(cgRect: h.frame) ?? screen
                finish(.window(info: h, screen: s))
            } else {
                finish(.fullscreen(screen: screen))
            }
            return
        }
        guard let s = activeScreen else { return }
        if let sel = selection, sel.width >= 4, sel.height >= 4 {
            finish(.area(screen: s, rect: sel))
        } else {
            dragStart = nil
            selection = nil
            redraw()
        }
    }

    func screenFor(cgRect: CGRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: a.frame.size)).intersection(cgRect).area <
                b.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: b.frame.size)).intersection(cgRect).area
        }
    }

    func keyDown(_ e: NSEvent) {
        switch Int(e.keyCode) {
        case 53: finish(nil) // esc
        case 36, 76: // return
            finish(.fullscreen(screen: mouseScreen ?? NSScreen.under()))
        case 49: // space
            if dragStart != nil, selection != nil {
                spaceHeld = true
            } else if allowWindow {
                mode = mode == .area ? .window : .area
                updateHover()
                redraw()
            }
        default: break
        }
    }

    func keyUp(_ e: NSEvent) {
        if e.keyCode == 49 { spaceHeld = false }
    }

    func flagsChanged(_ e: NSEvent) {
        let flags = e.modifierFlags
        staleFlags.formIntersection(flags) // a released modifier is fresh from now on
        shiftHeld = flags.contains(.shift) && !staleFlags.contains(.shift)
        optionHeld = flags.contains(.option) && !staleFlags.contains(.option)
    }
}

extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

final class SelectionWindow: NSPanel {
    init(screen: NSScreen, controller: SelectionController) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        becomesKeyOnlyIfNeeded = false
        isFloatingPanel = true
        CaptureChrome.mark(self)
        hidesOnDeactivate = false
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isReleasedWhenClosed = false
        contentView = SelectionView(screen: screen, controller: controller)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// Keeps AppKit from nudging the overlay below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Layer-based overlay: mouse movement only updates layer properties, so no CPU drawing happens per event.
final class SelectionView: NSView {
    let screen: NSScreen
    unowned let c: SelectionController

    private let snapLayer = CALayer()
    private let selLayer = CALayer()
    /// Dims everything outside the selection, so what will be captured is shown as it is.
    private let dimLayer = CAShapeLayer()
    private let windowLayer = CALayer()
    private let hLine = CALayer()
    private let vLine = CALayer()
    private let label = DigitLabel()
    private let magLayer = CALayer()
    private let magImage = CALayer()
    private let magCenter = CALayer()
    private let magLabel = CATextLayer()

    init(screen: NSScreen, controller: SelectionController) {
        self.screen = screen
        self.c = controller
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        let root = layer!
        let scale = screen.backingScaleFactor
        // Practically invisible, but keeps the window hit-testable everywhere (GPU-composited, not drawn).
        root.backgroundColor = NSColor.black.withAlphaComponent(0.004).cgColor
        for l in [snapLayer, windowLayer, dimLayer, selLayer, hLine, vLine, magLayer, label] { root.addSublayer(l) }
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        dimLayer.frame = bounds
        dimLayer.isHidden = true
        if Prefs.freezeScreen, let snap = c.snapshots[screen.displayID] {
            snapLayer.contents = snap
            snapLayer.frame = bounds
        }
        windowLayer.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.25).cgColor
        selLayer.backgroundColor = NSColor.clear.cgColor
        selLayer.borderColor = NSColor(white: 1, alpha: 0.9).cgColor
        selLayer.borderWidth = 1
        selLayer.shadowColor = NSColor.black.cgColor
        selLayer.shadowOpacity = 0.5
        selLayer.shadowRadius = 1
        selLayer.shadowOffset = .zero
        for l in [hLine, vLine] { l.backgroundColor = NSColor.white.withAlphaComponent(0.6).cgColor }
        label.setup(scale: scale)
        // magnifier
        magLayer.bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
        magLayer.cornerRadius = 14
        magLayer.masksToBounds = true
        magLayer.borderColor = NSColor.white.withAlphaComponent(0.6).cgColor
        magLayer.borderWidth = 1
        magLayer.backgroundColor = NSColor.black.cgColor
        magImage.frame = magLayer.bounds
        magImage.magnificationFilter = .nearest
        magLayer.addSublayer(magImage)
        let cell = 128.0 / 15.0
        magCenter.frame = CGRect(x: 7 * cell, y: 7 * cell, width: cell, height: cell)
        magCenter.borderColor = NSColor.white.cgColor
        magCenter.borderWidth = 1.5
        magLayer.addSublayer(magCenter)
        magLabel.contentsScale = scale
        magLabel.fontSize = 10
        magLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        magLabel.alignmentMode = .center
        magLabel.foregroundColor = NSColor.white.cgColor
        magLabel.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        magLabel.frame = CGRect(x: 0, y: 128 - 16, width: 128, height: 16)
        magLayer.addSublayer(magLabel)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
        update()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    private func pt(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { c.mouseMoved(pt(e), screen: screen) }
    override func mouseDown(with e: NSEvent) { window?.makeKey(); c.flagsChanged(e); c.mouseDown(pt(e), screen: screen) }
    // Modifiers come from the event itself, so a ⇧ still held from ⇧⌘4 can't stick.
    override func mouseDragged(with e: NSEvent) { c.flagsChanged(e); c.mouseDragged(pt(e), screen: screen) }
    override func mouseUp(with e: NSEvent) { c.mouseUp(pt(e), screen: screen) }
    override func rightMouseDown(with event: NSEvent) { c.finish(nil) }
    override func keyDown(with e: NSEvent) { c.keyDown(e) }
    override func keyUp(with e: NSEvent) { c.keyUp(e) }
    override func flagsChanged(with e: NSEvent) { c.flagsChanged(e) }

    /// Layer frames use the flipped (top-left) coordinate space of this view.
    func update() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let isMouseHere = c.mouseScreen == screen
        let m = c.mouse

        if c.mode == .window, let h = c.hovered {
            windowLayer.isHidden = false
            windowLayer.frame = screen.localRect(fromCGGlobal: h.frame)
        } else {
            windowLayer.isHidden = true
        }

        let sel = (c.mode == .area && c.activeScreen == screen) ? c.selection : nil
        if let sel {
            selLayer.isHidden = false
            selLayer.frame = sel
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(sel)
            dimLayer.path = path
            dimLayer.isHidden = false
        } else {
            selLayer.isHidden = true
            dimLayer.isHidden = true
        }

        let showCross = isMouseHere && c.mode == .area && Prefs.showCrosshair && sel == nil
        hLine.isHidden = !showCross
        vLine.isHidden = !showCross
        if showCross {
            hLine.frame = CGRect(x: 0, y: m.y, width: bounds.width, height: 1)
            vLine.frame = CGRect(x: m.x, y: 0, width: 1, height: bounds.height)
        }

        label.isHidden = !(isMouseHere && c.mode == .area)
        if !label.isHidden {
            let a = sel.map { Int($0.width) } ?? Int(m.x)
            let b = sel.map { Int($0.height) } ?? Int(m.y)
            label.set(a, b)
            let size = label.size
            var o = CGPoint(x: m.x + 12, y: m.y + 10)
            if o.x + size.width > bounds.width - 4 { o.x = m.x - 24 - size.width }
            if o.y + size.height > bounds.height - 4 { o.y = m.y - 20 - size.height }
            label.frame = CGRect(origin: o, size: size)
        }

        let snap = c.snapshots[screen.displayID]
        magLayer.isHidden = !(isMouseHere && c.mode == .area && Prefs.showMagnifier && snap != nil)
        if !magLayer.isHidden, let snap {
            let size: CGFloat = 128, pixels: CGFloat = 15
            var origin = CGPoint(x: m.x + 24, y: m.y + 44)
            if origin.x + size > bounds.width { origin.x = m.x - 24 - size }
            if origin.y + size > bounds.height { origin.y = m.y - 24 - size }
            magLayer.frame = CGRect(origin: origin, size: CGSize(width: size, height: size))
            let scale = CGFloat(snap.width) / bounds.width
            let src = CGRect(x: (m.x * scale).rounded(.down) - 7, y: (m.y * scale).rounded(.down) - 7, width: pixels, height: pixels)
            magImage.contents = snap.cropping(to: src)
            magLabel.string = "\(Int(m.x)), \(Int(m.y))  " + (pixelColor(snap, at: CGPoint(x: m.x * scale, y: m.y * scale)) ?? "")
        }
    }

    private func pixelColor(_ img: CGImage, at p: CGPoint) -> String? {
        let r = CGRect(x: p.x.rounded(.down), y: p.y.rounded(.down), width: 1, height: 1)
        guard let px = img.cropping(to: r), let ctx = makeContext(width: 1, height: 1) else { return nil }
        ctx.draw(px, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return String(format: "#%02X%02X%02X", data[0], data[1], data[2])
    }
}

/// Two right-aligned lines of digits built from pre-rendered glyph images: updating the numbers only swaps
/// layer contents, so nothing is rasterized per mouse event.
final class DigitLabel: CALayer {
    private static var glyphCache: [CGFloat: [CGImage]] = [:]
    private var glyphs: [CGImage] = []
    private var cells: [[CALayer]] = [[], []]
    private let maxDigits = 5
    private var glyphSize = CGSize(width: 7, height: 13)
    private var last = (-1, -1)

    var size: CGSize { CGSize(width: glyphSize.width * CGFloat(maxDigits) + 4, height: glyphSize.height * 2) }

    func setup(scale: CGFloat) {
        glyphs = DigitLabel.glyphs(scale: scale)
        if let g = glyphs.first { glyphSize = CGSize(width: CGFloat(g.width) / scale, height: CGFloat(g.height) / scale) }
        for row in 0..<2 {
            for i in 0..<maxDigits {
                let l = CALayer()
                l.contentsScale = scale
                l.frame = CGRect(x: CGFloat(i) * glyphSize.width, y: CGFloat(row) * glyphSize.height, width: glyphSize.width, height: glyphSize.height)
                addSublayer(l)
                cells[row].append(l)
            }
        }
    }

    func set(_ a: Int, _ b: Int) {
        guard (a, b) != last else { return }
        last = (a, b)
        for (row, v) in [a, b].enumerated() {
            let digits = Array(String(max(0, v))).compactMap { $0.wholeNumberValue }.suffix(maxDigits)
            let pad = maxDigits - digits.count
            for i in 0..<maxDigits {
                let cell = cells[row][i]
                if i < pad { cell.isHidden = true } else {
                    cell.isHidden = false
                    cell.contents = glyphs[digits[digits.startIndex + i - pad]]
                }
            }
        }
    }

    private static func glyphs(scale: CGFloat) -> [CGImage] {
        if let g = glyphCache[scale] { return g }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.9)
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = .zero
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .shadow: shadow]
        let w = ceil(NSAttributedString(string: "0", attributes: attrs).size().width) + 1, h: CGFloat = 13
        let out: [CGImage] = (0...9).compactMap { d in
            guard let ctx = makeContext(width: Int(w * scale), height: Int(h * scale)) else { return nil }
            ctx.scaleBy(x: scale, y: scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSAttributedString(string: "\(d)", attributes: attrs).draw(at: CGPoint(x: 0.5, y: 0))
            NSGraphicsContext.restoreGraphicsState()
            return ctx.makeImage()
        }
        glyphCache[scale] = out
        return out
    }
}
