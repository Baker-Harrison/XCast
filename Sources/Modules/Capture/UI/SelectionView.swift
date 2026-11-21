import AppKit
import XCastKit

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
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class SelectionView: NSView {
    let screen: NSScreen
    unowned let c: SelectionController

    private let snapLayer = CALayer()
    private let selLayer = CALayer()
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
        root.backgroundColor = NSColor.black.withAlphaComponent(0.004).cgColor
        for l in [snapLayer, windowLayer, dimLayer, selLayer, hLine, vLine, magLayer, label] { root.addSublayer(l) }
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        dimLayer.frame = bounds
        dimLayer.isHidden = true
        if c.services.config.freezeScreen, let snap = c.snapshots[screen.displayID] {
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
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    private func pt(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { c.mouseMoved(pt(e), screen: screen) }
    override func mouseDown(with e: NSEvent) { window?.makeKey(); c.flagsChanged(e); c.mouseDown(pt(e), screen: screen) }
    override func mouseDragged(with e: NSEvent) { c.flagsChanged(e); c.mouseDragged(pt(e), screen: screen) }
    override func mouseUp(with e: NSEvent) { c.mouseUp(pt(e), screen: screen) }
    override func rightMouseDown(with event: NSEvent) { c.finish(nil) }
    override func keyDown(with e: NSEvent) { c.keyDown(e) }
    override func keyUp(with e: NSEvent) { c.keyUp(e) }
    override func flagsChanged(with e: NSEvent) { c.flagsChanged(e) }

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

        let showCross = isMouseHere && c.mode == .area && c.services.config.showCrosshair && sel == nil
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
        magLayer.isHidden = !(isMouseHere && c.mode == .area && c.services.config.showMagnifier && snap != nil)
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

final class DigitLabel: CALayer {
    @MainActor private static var glyphCache: [CGFloat: [CGImage]] = [:]
    @MainActor static func purgeCache() { glyphCache.removeAll() }
    private var glyphs: [CGImage] = []
    private var cells: [[CALayer]] = [[], []]
    private let maxDigits = 5
    private var glyphSize = CGSize(width: 7, height: 13)
    private var last = (-1, -1)

    var size: CGSize { CGSize(width: glyphSize.width * CGFloat(maxDigits) + 4, height: glyphSize.height * 2) }

    @MainActor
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

    @MainActor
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
