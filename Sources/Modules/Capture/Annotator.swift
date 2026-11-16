import AppKit
import SwiftUI
import Combine
import XCastKit

@MainActor
final class EditorModel: ObservableObject {
    @Published var tool: Tool = .arrow
    @Published var color: NSColor = .systemRed
    @Published var lineWidth: CGFloat = 6
    @Published var fontSize: CGFloat = 32
    @Published var bg = BackgroundSettings()
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var cropPending = false
    @Published var hasSelection = false
    weak var canvas: CanvasView?

    static let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple, .systemPink, .white, .black]
}

struct EditorState {
    var annotations: [Annotation] = []
    var crop: CGRect?
}

// MARK: - Canvas

final class CanvasView: NSView, NSTextFieldDelegate {
    let renderer: AnnotationRenderer
    let model: EditorModel
    var state = EditorState() { didSet { if liveIndex == nil { needsDisplay = true } } }
    private var undoStack: [EditorState] = []
    private var redoStack: [EditorState] = []
    private(set) var dirty = false
    private var cancellables: Set<AnyCancellable> = []
    let imageScale: CGFloat

    // transform
    private var viewScale: CGFloat = 1
    private var viewOffset: CGPoint = .zero

    // interaction
    private var drawingIndex: Int?
    private var selectedIndex: Int? { didSet { model.hasSelection = selectedIndex != nil; needsDisplay = true } }
    private var dragMode: DragMode = .none { didSet { liveModeChanged() } }
    private var lastPoint: CGPoint = .zero
    private var pendingCrop: CGRect?
    private var cropStart: CGPoint?
    private var textField: NSTextField?
    private var editingTextIndex: Int?
    private var editingTextOrigin: CGPoint = .zero

    enum DragMode { case none, draw, move, handleStart, handleEnd, crop }

    init(image: CGImage, scale: CGFloat, model: EditorModel) {
        renderer = AnnotationRenderer(base: image)
        self.model = model
        self.imageScale = max(1, scale)
        super.init(frame: .zero)
        setupLayers()
        model.canvas = self
        model.$bg.dropFirst().sink { [weak self] _ in self?.needsDisplay = true }.store(in: &cancellables)
        model.$color.dropFirst().sink { [weak self] c in self?.applyToSelection { $0.color = c } }.store(in: &cancellables)
        model.$lineWidth.dropFirst().sink { [weak self] w in self?.applyToSelection { $0.lineWidth = w } }.store(in: &cancellables)
        model.$fontSize.dropFirst().sink { [weak self] s in self?.applyToSelection { if $0.tool == .text || $0.tool == .counter { $0.fontSize = s } } }.store(in: &cancellables)
        model.$tool.dropFirst().sink { [weak self] t in
            guard let self else { return }
            self.commitText()
            if t != .select { self.selectedIndex = nil }
            if t != .crop { self.pendingCrop = nil; self.model.cropPending = false }
            if t == .crop { self.pendingCrop = self.state.crop ?? self.renderer.imageRect; self.model.cropPending = true }
            self.window?.invalidateCursorRects(for: self)
            self.needsDisplay = true
        }.store(in: &cancellables)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    var isEditingText: Bool { textField != nil }

    func cancelCurrentInteraction() -> Bool {
        if model.tool == .crop {
            pendingCrop = nil
            model.cropPending = false
            model.tool = .select
            return true
        }
        if selectedIndex != nil {
            selectedIndex = nil
            return true
        }
        return false
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: model.tool == .select ? .arrow : (model.tool == .text ? .iBeam : .crosshair))
    }

    var contentRect: CGRect { state.crop ?? renderer.imageRect }

    private func applyToSelection(_ f: (inout Annotation) -> Void) {
        guard let i = selectedIndex, state.annotations.indices.contains(i) else { return }
        pushUndo()
        f(&state.annotations[i])
    }

    // MARK: undo

    func pushUndo() {
        undoStack.append(state)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        dirty = true
        syncUndo()
    }
    func undo() {
        commitText()
        guard let s = undoStack.popLast() else { return }
        redoStack.append(state)
        state = s
        selectedIndex = nil
        syncUndo()
    }
    func redo() {
        guard let s = redoStack.popLast() else { return }
        undoStack.append(state)
        state = s
        selectedIndex = nil
        syncUndo()
    }
    private func syncUndo() {
        model.canUndo = !undoStack.isEmpty
        model.canRedo = !redoStack.isEmpty
    }
    func markClean() { dirty = false }

    // MARK: geometry

    private func updateTransform() {
        let doc = model.tool == .crop ? renderer.imageRect : BackgroundRenderer.documentRect(content: contentRect, bg: model.bg)
        let margin: CGFloat = 24
        let avail = CGSize(width: max(10, bounds.width - margin * 2), height: max(10, bounds.height - margin * 2))
        viewScale = min(avail.width / doc.width, avail.height / doc.height, 1 / imageScale * 1.0)
        if viewScale <= 0 { viewScale = 1 }
        let size = CGSize(width: doc.width * viewScale, height: doc.height * viewScale)
        viewOffset = CGPoint(x: (bounds.width - size.width) / 2 - doc.minX * viewScale,
                             y: (bounds.height - size.height) / 2 - doc.minY * viewScale)
    }

    private func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - viewOffset.x) / viewScale, y: (p.y - viewOffset.y) / viewScale)
    }
    private func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * viewScale + viewOffset.x, y: p.y * viewScale + viewOffset.y)
    }

    // MARK: drawing
    //
    // The (potentially huge) screenshot is shown by a GPU-composited CALayer and never redrawn by the CPU.
    // Only the vector annotations are drawn per frame, by `overlay`.

    private let bgLayer = CALayer()
    private let shadowLayer = CALayer()
    private let contentLayer = CALayer()
    private let baseLayer = CALayer()
    private var overlay: CanvasOverlay!
    private var liveView: CanvasOverlay!
    private var bgKey = ""

    private func setupLayers() {
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        let root = layer!
        root.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        baseLayer.contents = (renderer.surface as Any?) ?? renderer.base
        baseLayer.contentsGravity = .resize
        baseLayer.minificationFilter = .trilinear
        baseLayer.anchorPoint = .zero
        contentLayer.masksToBounds = true
        contentLayer.anchorPoint = .zero
        contentLayer.addSublayer(baseLayer)
        shadowLayer.backgroundColor = NSColor.white.cgColor
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.45
        shadowLayer.shadowOffset = .zero
        shadowLayer.anchorPoint = .zero
        bgLayer.anchorPoint = .zero
        bgLayer.contentsGravity = .resize
        for l in [bgLayer, shadowLayer, contentLayer] { root.addSublayer(l) }
        overlay = CanvasOverlay(canvas: self)
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        liveView = CanvasOverlay(canvas: self, live: true)
        liveView.isHidden = true
        addSubview(liveView)
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        syncLayers()
        overlay.needsDisplay = true
    }

    override func layout() {
        super.layout()
        overlay.frame = bounds
        needsDisplay = true
    }

    private static let checker: CGColor = {
        let img = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            NSColor(white: 0.9, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 10, height: 10).fill()
            NSRect(x: 10, y: 10, width: 10, height: 10).fill()
            return true
        }
        return NSColor(patternImage: img).cgColor
    }()

    private func syncLayers() {
        updateTransform()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let cropping = model.tool == .crop
        let content = cropping ? renderer.imageRect : contentRect
        let bg = cropping ? BackgroundSettings() : model.bg
        let vContent = CGRect(x: content.minX * viewScale + viewOffset.x, y: content.minY * viewScale + viewOffset.y,
                              width: content.width * viewScale, height: content.height * viewScale)
        let radius = bg.enabled ? min(bg.cornerRadius, min(content.width, content.height) / 2) * viewScale : 0
        contentLayer.frame = vContent
        contentLayer.cornerRadius = radius
        contentLayer.backgroundColor = bg.enabled ? nil : CanvasView.checker
        baseLayer.frame = CGRect(x: -content.minX * viewScale, y: -content.minY * viewScale,
                                 width: renderer.imageRect.width * viewScale, height: renderer.imageRect.height * viewScale)
        shadowLayer.isHidden = !(bg.enabled && bg.shadow)
        if !shadowLayer.isHidden {
            shadowLayer.frame = vContent
            shadowLayer.cornerRadius = radius
            shadowLayer.shadowRadius = max(20, bg.padding * 0.4) * viewScale / 2
            shadowLayer.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: vContent.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        bgLayer.isHidden = !bg.enabled
        if bg.enabled {
            let doc = BackgroundRenderer.documentRect(content: content, bg: bg)
            let vDoc = CGRect(x: doc.minX * viewScale + viewOffset.x, y: doc.minY * viewScale + viewOffset.y, width: doc.width * viewScale, height: doc.height * viewScale)
            bgLayer.frame = vDoc
            let px = window?.backingScaleFactor ?? 2
            let w = Int(vDoc.width * px), h = Int(vDoc.height * px)
            let key = "\(bg.fill)|\(w)x\(h)"
            if key != bgKey, let ctx = makeContext(width: w, height: h) {
                bgKey = key
                ctx.translateBy(x: 0, y: CGFloat(h))
                ctx.scaleBy(x: CGFloat(w) / doc.width, y: -CGFloat(h) / doc.height)
                ctx.translateBy(x: -doc.minX, y: -doc.minY)
                BackgroundRenderer.drawBackground(ctx, doc: doc, bg: bg, wallpaper: bg.fill == .wallpaper ? BackgroundRenderer.wallpaper() : nil)
                bgLayer.contents = ctx.makeImage()
            }
        }
    }

    // MARK: live drag layer

    /// Index of the annotation currently being drawn/moved; it is rendered in a small separate view
    /// so the full overlay isn't redrawn on every mouse event.
    private var liveIndex: Int? {
        let i: Int?
        switch dragMode {
        case .draw: i = drawingIndex
        case .move, .handleStart, .handleEnd: i = selectedIndex
        default: i = nil
        }
        guard let i, state.annotations.indices.contains(i), state.annotations[i].tool != .spotlight else { return nil }
        return i
    }

    private func liveModeChanged() {
        guard overlay != nil else { return }
        if liveIndex != nil {
            liveView.isHidden = false
            updateLive()
        } else {
            liveView.isHidden = true
        }
        overlay.needsDisplay = true
    }

    private func updateLive() {
        guard let i = liveIndex else { return }
        let a = state.annotations[i]
        let pad = a.lineWidth * 3 + 14 / viewScale
        let r = a.bounds.insetBy(dx: -pad, dy: -pad)
        let v = CGRect(x: r.minX * viewScale + viewOffset.x, y: r.minY * viewScale + viewOffset.y,
                       width: r.width * viewScale, height: r.height * viewScale).integral.intersection(bounds)
        if v.isNull || v.isEmpty { liveView.isHidden = true; return }
        liveView.isHidden = false
        if liveView.frame != v { liveView.frame = v }
        liveView.needsDisplay = true
    }

    fileprivate func drawLive(_ ctx: CGContext, origin: CGPoint) {
        guard let i = liveIndex else { return }
        let a = state.annotations[i]
        ctx.saveGState()
        ctx.translateBy(x: viewOffset.x - origin.x, y: viewOffset.y - origin.y)
        ctx.scaleBy(x: viewScale, y: viewScale)
        ctx.saveGState()
        ctx.clip(to: model.tool == .crop ? renderer.imageRect : contentRect)
        renderer.drawSingle(a, ctx)
        ctx.restoreGState()
        if i == selectedIndex, model.tool == .select {
            let hair = 1 / viewScale
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(hair * 1.5)
            ctx.setLineDash(phase: 0, lengths: [4 * hair, 3 * hair])
            ctx.stroke(a.bounds.insetBy(dx: -4 * hair, dy: -4 * hair))
            ctx.setLineDash(phase: 0, lengths: [])
            if a.tool.isTwoPoint { for p in [a.start, a.end] { drawHandle(ctx, at: p, hair: hair) } }
        }
        ctx.restoreGState()
    }

    /// Called by the overlay view: annotations, selection and crop UI.
    fileprivate func drawOverlay(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: viewOffset.x, y: viewOffset.y)
        ctx.scaleBy(x: viewScale, y: viewScale)

        let cropping = model.tool == .crop
        let content = cropping ? renderer.imageRect : contentRect
        ctx.saveGState()
        if model.bg.enabled && !cropping {
            let r = min(model.bg.cornerRadius, min(content.width, content.height) / 2)
            ctx.addPath(CGPath(roundedRect: content, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.clip()
        } else {
            ctx.clip(to: content)
        }
        var skip = Set<Int>()
        if let e = editingTextIndex { skip.insert(e) }
        if let l = liveIndex { skip.insert(l) }
        renderer.renderOverlay(ctx, annotations: state.annotations, doc: content, skip: skip)
        ctx.restoreGState()

        let hair = 1 / viewScale
        if let i = selectedIndex, i != liveIndex, state.annotations.indices.contains(i), model.tool == .select {
            let a = state.annotations[i]
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(hair * 1.5)
            ctx.setLineDash(phase: 0, lengths: [4 * hair, 3 * hair])
            ctx.stroke(a.bounds.insetBy(dx: -4 * hair, dy: -4 * hair))
            ctx.setLineDash(phase: 0, lengths: [])
            if a.tool.isTwoPoint {
                for p in [a.start, a.end] { drawHandle(ctx, at: p, hair: hair) }
            }
        }

        if cropping, let c = pendingCrop {
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.addRect(renderer.imageRect)
            ctx.addRect(c)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(hair * 1.5)
            ctx.stroke(c)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(hair)
            for k in 1...2 {
                let x = c.minX + c.width * CGFloat(k) / 3, y = c.minY + c.height * CGFloat(k) / 3
                ctx.move(to: CGPoint(x: x, y: c.minY)); ctx.addLine(to: CGPoint(x: x, y: c.maxY))
                ctx.move(to: CGPoint(x: c.minX, y: y)); ctx.addLine(to: CGPoint(x: c.maxX, y: y))
            }
            ctx.strokePath()
            let label = NSAttributedString(string: " \(Int(c.width)) × \(Int(c.height)) ", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12 * hair, weight: .medium),
                .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7),
            ])
            label.draw(at: CGPoint(x: c.minX + 6 * hair, y: c.minY + 6 * hair))
        }
        ctx.restoreGState()
    }

    private func drawHandle(_ ctx: CGContext, at p: CGPoint, hair: CGFloat) {
        let r = CGRect(x: p.x - 5 * hair, y: p.y - 5 * hair, width: 10 * hair, height: 10 * hair)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: r)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5 * hair)
        ctx.strokeEllipse(in: r)
    }

    // MARK: mouse

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = toImage(convert(e.locationInWindow, from: nil))
        lastPoint = p
        let shiftConstrain = e.modifierFlags.contains(.shift)
        _ = shiftConstrain

        if textField != nil { commitText(); return }

        switch model.tool {
        case .select:
            let tol = 6 / viewScale
            if let i = selectedIndex, state.annotations.indices.contains(i), state.annotations[i].tool.isTwoPoint {
                let a = state.annotations[i]
                if hypot(p.x - a.start.x, p.y - a.start.y) < 9 / viewScale { pushUndo(); dragMode = .handleStart; return }
                if hypot(p.x - a.end.x, p.y - a.end.y) < 9 / viewScale { pushUndo(); dragMode = .handleEnd; return }
            }
            if let i = state.annotations.indices.reversed().first(where: { state.annotations[$0].hitTest(p, tolerance: tol) }) {
                selectedIndex = i
                if e.clickCount == 2, state.annotations[i].tool == .text {
                    beginText(at: state.annotations[i].start, editing: i)
                    return
                }
                pushUndo()
                dragMode = .move
            } else {
                selectedIndex = nil
                dragMode = .none
            }
        case .crop:
            cropStart = p
            dragMode = .crop
        case .text:
            if let i = state.annotations.indices.reversed().first(where: { state.annotations[$0].tool == .text && state.annotations[$0].bounds.contains(p) }) {
                beginText(at: state.annotations[i].start, editing: i)
            } else {
                beginText(at: CGPoint(x: p.x, y: p.y - model.fontSize * 0.6), editing: nil)
            }
        case .counter:
            pushUndo()
            let n = (state.annotations.filter { $0.tool == .counter }.map(\.number).max() ?? 0) + 1
            var a = Annotation(tool: .counter, start: p, end: p, color: model.color, lineWidth: model.lineWidth)
            a.fontSize = model.fontSize
            a.number = n
            state.annotations.append(a)
            dragMode = .none
        default:
            pushUndo()
            var a = Annotation(tool: model.tool, start: p, end: p, color: model.color, lineWidth: model.lineWidth)
            if model.tool == .pen || model.tool == .highlighter { a.points = [p] }
            state.annotations.append(a)
            drawingIndex = state.annotations.count - 1
            dragMode = .draw
        }
    }

    override func mouseDragged(with e: NSEvent) {
        var p = toImage(convert(e.locationInWindow, from: nil))
        let shift = e.modifierFlags.contains(.shift)
        defer { lastPoint = p; if liveIndex != nil { updateLive() } else { needsDisplay = true } }
        switch dragMode {
        case .draw:
            guard let i = drawingIndex else { return }
            var a = state.annotations[i]
            if a.tool == .pen || a.tool == .highlighter {
                if shift, let f = a.points.first { a.points = [f, constrain(f, p, lineOnly: true)] }
                else { a.points.append(p) }
            } else {
                a.end = shift ? constrain(a.start, p, lineOnly: a.tool == .arrow || a.tool == .line) : p
            }
            state.annotations[i] = a
        case .move:
            guard let i = selectedIndex else { return }
            state.annotations[i].offset(p.x - lastPoint.x, p.y - lastPoint.y)
        case .handleStart:
            guard let i = selectedIndex else { return }
            state.annotations[i].start = p
        case .handleEnd:
            guard let i = selectedIndex else { return }
            state.annotations[i].end = p
        case .crop:
            guard let s = cropStart else { return }
            p.x = min(max(p.x, 0), renderer.imageRect.maxX)
            p.y = min(max(p.y, 0), renderer.imageRect.maxY)
            if shift { p = constrain(s, p, lineOnly: false) }
            pendingCrop = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y)).integral
        case .none: break
        }
    }

    override func mouseUp(with e: NSEvent) {
        if dragMode == .draw, let i = drawingIndex, state.annotations.indices.contains(i) {
            let a = state.annotations[i]
            let tiny = (a.tool == .pen || a.tool == .highlighter) ? a.points.count < 2 : hypot(a.end.x - a.start.x, a.end.y - a.start.y) < 3
            if tiny, a.tool != .pen, a.tool != .highlighter {
                state.annotations.remove(at: i)
                undoStack.removeLast()
                syncUndo()
            }
        }
        if dragMode == .crop, let c = pendingCrop, c.width < 4 || c.height < 4 { pendingCrop = renderer.imageRect }
        drawingIndex = nil
        dragMode = .none
        needsDisplay = true
    }

    private func constrain(_ s: CGPoint, _ p: CGPoint, lineOnly: Bool) -> CGPoint {
        let dx = p.x - s.x, dy = p.y - s.y
        if lineOnly {
            let angle = atan2(dy, dx)
            let snapped = (angle / (.pi / 4)).rounded() * (.pi / 4)
            let len = hypot(dx, dy)
            return CGPoint(x: s.x + cos(snapped) * len, y: s.y + sin(snapped) * len)
        }
        let m = max(abs(dx), abs(dy))
        return CGPoint(x: s.x + (dx < 0 ? -m : m), y: s.y + (dy < 0 ? -m : m))
    }

    // MARK: crop

    func applyCrop() {
        guard let c = pendingCrop else { return }
        pushUndo()
        state.crop = c == renderer.imageRect ? nil : c
        pendingCrop = nil
        model.cropPending = false
        model.tool = .select
    }

    func resetCrop() {
        pushUndo()
        state.crop = nil
        pendingCrop = renderer.imageRect
        needsDisplay = true
    }

    // MARK: text

    private func beginText(at p: CGPoint, editing index: Int?) {
        commitText()
        editingTextIndex = index
        editingTextOrigin = p
        let existing = index.map { state.annotations[$0] }
        let fontSize = (existing?.fontSize ?? model.fontSize) * viewScale
        let tf = NSTextField(string: existing?.text ?? "")
        tf.font = .systemFont(ofSize: fontSize, weight: .bold)
        tf.textColor = existing?.color ?? model.color
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.isEditable = true
        tf.cell?.wraps = false
        tf.cell?.isScrollable = true
        tf.delegate = self
        tf.placeholderString = "Type text"
        let vp = toView(p)
        tf.frame = NSRect(x: vp.x - 2, y: vp.y, width: max(200, bounds.width - vp.x - 10), height: fontSize * 1.35)
        addSubview(tf)
        window?.makeFirstResponder(tf)
        textField = tf
        needsDisplay = true
    }

    func commitText() {
        guard let tf = textField else { return }
        textField = nil
        let text = tf.stringValue
        tf.removeFromSuperview()
        if let i = editingTextIndex, state.annotations.indices.contains(i) {
            pushUndo()
            if text.isEmpty { state.annotations.remove(at: i) } else { state.annotations[i].text = text }
        } else if !text.isEmpty {
            pushUndo()
            var a = Annotation(tool: .text, start: editingTextOrigin, end: editingTextOrigin, color: model.color, lineWidth: model.lineWidth)
            a.text = text
            a.fontSize = model.fontSize
            state.annotations.append(a)
        }
        editingTextIndex = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) || sel == #selector(NSResponder.cancelOperation(_:)) {
            commitText()
            return true
        }
        return false
    }

    // MARK: keys

    override func keyDown(with e: NSEvent) {
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 51, 117: // delete
            if let i = selectedIndex, state.annotations.indices.contains(i) {
                pushUndo()
                state.annotations.remove(at: i)
                selectedIndex = nil
            }
        case 53:
            _ = cancelCurrentInteraction()
        case 36, 76:
            if model.tool == .crop { applyCrop() }
        case 123, 124, 125, 126:
            guard let i = selectedIndex else { return }
            let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
            pushUndo()
            switch e.keyCode {
            case 123: state.annotations[i].offset(-step, 0)
            case 124: state.annotations[i].offset(step, 0)
            case 125: state.annotations[i].offset(0, step)
            default: state.annotations[i].offset(0, -step)
            }
        default:
            if e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let t = Tool.allCases.first(where: { $0.shortcut == chars }) {
                model.tool = t
            } else {
                super.keyDown(with: e)
            }
        }
    }

    // MARK: export

    func renderFinal() -> CGImage? {
        commitText()
        let content = contentRect
        let doc = BackgroundRenderer.documentRect(content: content, bg: model.bg)
        guard let ctx = makeContext(width: Int(doc.width), height: Int(doc.height)) else { return nil }
        ctx.translateBy(x: 0, y: doc.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -doc.minX, y: -doc.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        renderer.render(ctx, annotations: state.annotations, content: content, bg: model.bg)
        NSGraphicsContext.restoreGraphicsState()
        let out = ctx.makeImage()
        DispatchQueue.main.async { malloc_zone_pressure_relief(nil, 0) } // hand freed export buffers back to the OS
        return out
    }
}

/// Transparent view above the image layer that draws annotations. Mouse events fall through to the canvas.
final class CanvasOverlay: NSView {
    unowned let canvas: CanvasView
    let live: Bool
    init(canvas: CanvasView, live: Bool = false) {
        self.canvas = canvas
        self.live = live
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if live { canvas.drawLive(ctx, origin: frame.origin) } else { canvas.drawOverlay(ctx) }
    }
}

@MainActor
final class EditorSession {
    let model = EditorModel()
    let canvas: CanvasView
    var item: CaptureItem?
    var fileURL: URL?
    private(set) var hosted: HostedEditor!
    private var discardArmed = false

    init(image: CGImage, item: CaptureItem?, fileURL: URL?) {
        self.item = item
        self.fileURL = fileURL
        let scale = CGFloat(item?.scale ?? Double(NSScreen.main?.backingScaleFactor ?? 2))
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let points = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let size = CGSize(width: min(max(points.width + 80, 1040), visible.width * 0.95),
                          height: min(max(points.height + 150, 600), visible.height * 0.9))
        canvas = CanvasView(image: image, scale: scale, model: model)
        let toolbar = NSHostingView(rootView: EditorToolbar(model: model, session: self))
        let container = NSView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(toolbar)
        container.addSubview(canvas)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: container.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: EditorToolbar.height),
            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        hosted = HostedEditor(
            title: "Annotate",
            preferredSize: size,
            contentView: container,
            footerHints: [
                .init(keys: "⌘S", label: "Save"),
                .init(keys: "⌘C", label: "Copy"),
                .init(keys: "⌘P", label: "Pin"),
                .init(keys: "⌘Z", label: "Undo"),
            ],
            focus: { [weak self] in self?.focusCanvas() },
            handleKey: { [weak self] event in self?.handleKey(event) ?? false },
            handleEscape: { [weak self] in self?.handleEscape() ?? false },
            didClose: { [weak self] in self.map { Annotator.sessionClosed($0) } })
    }

    private func focusCanvas() {
        canvas.window?.makeFirstResponder(canvas)
    }

    func handleEscape() -> Bool {
        if canvas.isEditingText {
            canvas.commitText()
            return true
        }
        if canvas.cancelCurrentInteraction() { return true }
        if canvas.dirty && !discardArmed {
            discardArmed = true
            Toast.show("Unsaved changes: ⌘S saves, Esc again discards", symbol: "exclamationmark.circle")
            return true
        }
        return false
    }

    func handleKey(_ e: NSEvent) -> Bool {
        discardArmed = false
        guard e.modifierFlags.contains(.command) else { return false }
        let c = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let shift = e.modifierFlags.contains(.shift)
        if canvas.isEditingText, ["c", "v", "x", "a", "z"].contains(c) { return false }
        switch c {
        case "z": shift ? canvas.redo() : canvas.undo(); return true
        case "c": copyImage(); return true
        case "s": shift ? saveAs() : save(); return true
        case "p": pin(); return true
        default: return false
        }
    }

    func copyImage() {
        guard let img = canvas.renderFinal() else { return }
        Clipboard.copy(img)
        Toast.show("Copied to clipboard")
    }

    func pin() {
        guard let img = canvas.renderFinal() else { return }
        PinWindow.pin(img, scale: canvas.imageScale)
    }

    func save() {
        guard let img = canvas.renderFinal() else { return }
        if let u = fileURL {
            let fmt = ImageFormat(rawValue: u.pathExtension.lowercased()) ?? (u.pathExtension.lowercased() == "jpeg" ? .jpg : .png)
            try? ImageExport.write(img, to: u, format: fmt)
            Toast.show("Saved \(u.lastPathComponent)")
        } else if var it = item {
            History.shared.replaceImage(it, with: img)
            it = History.shared.item(id: it.id) ?? it
            if let s = it.savedURL {
                let fmt = ImageFormat(rawValue: s.pathExtension.lowercased()) ?? Prefs.imageFormat
                try? ImageExport.write(img, to: s, format: fmt)
            } else if let u = Capture.shared.saveToDisk(img) {
                it.savedPath = u.path
                History.shared.update(it)
            }
            item = it
            Toast.show("Saved")
        } else {
            let it = History.shared.add(image: img, scale: canvas.imageScale)
            var it2 = it
            if let u = Capture.shared.saveToDisk(img) { it2.savedPath = u.path; History.shared.update(it2) }
            item = it2
            Toast.show("Saved")
        }
        discardArmed = false
        canvas.markClean()
    }

    func saveAs() {
        guard let img = canvas.renderFinal() else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = ImageFormat.allCases.map(\.utType)
        p.nameFieldStringValue = FileNamer.name() + "." + Prefs.imageFormat.ext
        p.directoryURL = Prefs.saveDirectory
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] r in
            guard r == .OK, let u = p.url else { return }
            let fmt = ImageFormat(rawValue: u.pathExtension.lowercased()) ?? (u.pathExtension.lowercased() == "jpeg" ? .jpg : .png)
            try? ImageExport.write(img, to: u, format: fmt)
            self?.canvas.markClean()
        }
        if let window = canvas.window {
            p.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(p.runModal())
        }
    }

    func dragFileURL() -> URL? {
        guard let img = canvas.renderFinal() else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("XCastCaptureDrag", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent(FileNamer.name()).appendingPathExtension(Prefs.imageFormat.ext)
        try? ImageExport.write(img, to: u, format: Prefs.imageFormat)
        return u
    }
}

@MainActor
enum Annotator {
    private(set) static var sessions: [EditorSession] = []

    static func open(image: CGImage, item: CaptureItem?, fileURL: URL? = nil) {
        let session = EditorSession(image: image, item: item, fileURL: fileURL)
        sessions.append(session)
        XCastHost.presentEditor(session.hosted)
    }

    static func closeAll() {
        for session in sessions { XCastHost.dismissEditor(session.hosted) }
    }

    fileprivate static func sessionClosed(_ session: EditorSession) {
        sessions.removeAll { $0 === session }
    }

    static func updateActivation() {}
}

struct EditorToolbar: View {
    static let height: CGFloat = 52

    @ObservedObject var model: EditorModel
    let session: EditorSession
    @State private var showColors = false
    @State private var showBG = false
    @State private var showWidth = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases) { t in
                    ToolButton(tool: t, isSelected: model.tool == t) { model.tool = t }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))

            HStack(spacing: 2) {
                IconButton(help: "Color", action: { showColors.toggle() }) {
                    Circle().fill(Color(nsColor: model.color)).frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                }
                .popover(isPresented: $showColors) { ColorPalette(model: model) }
                IconButton(help: "Stroke & text size", action: { showWidth.toggle() }) {
                    Image(systemName: "lineweight")
                }
                .popover(isPresented: $showWidth) { SizePopover(model: model) }
            }

            if model.cropPending {
                Button("Reset") { model.canvas?.resetCrop() }
                Button("Apply Crop") { model.canvas?.applyCrop() }.keyboardShortcut(.defaultAction)
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                IconButton(help: "Undo ⌘Z", action: { model.canvas?.undo() }) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.canUndo)
                IconButton(help: "Redo ⇧⌘Z", action: { model.canvas?.redo() }) { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!model.canRedo)
                IconButton(help: "Background", isActive: model.bg.enabled, action: { showBG.toggle() }) {
                    Image(systemName: model.bg.enabled ? "photo.artframe.circle.fill" : "photo.artframe")
                }
                .popover(isPresented: $showBG) { BackgroundPopover(model: model) }
                Image(systemName: "hand.draw")
                    .frame(width: 30, height: 30)
                    .help("Drag the image into another app")
                    .onDrag {
                        if let u = session.dragFileURL() { return NSItemProvider(contentsOf: u) ?? NSItemProvider() }
                        return NSItemProvider()
                    }
                IconButton(help: "Pin to screen ⌘P", action: { session.pin() }) { Image(systemName: "pin") }
            }

            Button("Copy") { session.copyImage() }.help("⌘C")
            Button("Save") { session.save() }.help("⌘S · Save As ⇧⌘S")
                .buttonStyle(.borderedProminent)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }
}

struct ToolButton: View {
    let tool: Tool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor : hovering ? Color.primary.opacity(0.08) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tool.title)
    }
}

struct IconButton<Label: View>: View {
    let help: String
    var isActive = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: 30, height: 30)
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? Color.primary.opacity(0.08) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct ColorPalette: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 5), spacing: 8) {
                ForEach(0..<EditorModel.palette.count, id: \.self) { i in
                    let c = EditorModel.palette[i]
                    Circle().fill(Color(nsColor: c)).frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary.opacity(c == model.color ? 0.9 : 0.2), lineWidth: c == model.color ? 2.5 : 1))
                        .onTapGesture { model.color = c }
                }
            }
            ColorPicker("Custom", selection: Binding(get: { Color(nsColor: model.color) }, set: { model.color = NSColor($0) }))
        }
        .padding(14)
    }
}

struct SizePopover: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stroke width: \(Int(model.lineWidth))").font(.caption)
            Slider(value: $model.lineWidth, in: 1...30)
            Text("Text / counter size: \(Int(model.fontSize))").font(.caption)
            Slider(value: $model.fontSize, in: 10...120)
        }
        .padding(14)
        .frame(width: 220)
    }
}

struct BackgroundPopover: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Background", isOn: $model.bg.enabled).toggleStyle(.switch).font(.headline)
            Group {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 6), spacing: 8) {
                    ForEach(0..<BackgroundSettings.gradients.count, id: \.self) { i in
                        let g = BackgroundSettings.gradients[i]
                        swatch(.gradient(i)) {
                            LinearGradient(colors: [Color(nsColor: g.0), Color(nsColor: g.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                    }
                    ForEach(0..<BackgroundSettings.solids.count, id: \.self) { i in
                        swatch(.solid(i)) { Color(nsColor: BackgroundSettings.solids[i]) }
                    }
                    swatch(.wallpaper) {
                        ZStack { Color.gray.opacity(0.3); Image(systemName: "photo").font(.system(size: 13)) }
                    }
                    swatch(.transparent) {
                        ZStack { Color.white; Image(systemName: "square.dashed").foregroundStyle(.gray) }
                    }
                }
                HStack { Text("Padding").frame(width: 70, alignment: .leading); Slider(value: $model.bg.padding, in: 0...300) }
                HStack { Text("Corners").frame(width: 70, alignment: .leading); Slider(value: $model.bg.cornerRadius, in: 0...60) }
                Toggle("Shadow", isOn: $model.bg.shadow)
                Picker("Aspect ratio", selection: $model.bg.aspect) {
                    ForEach(BGAspect.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            .disabled(!model.bg.enabled)
            .opacity(model.bg.enabled ? 1 : 0.5)
        }
        .padding(14)
        .frame(width: 300)
    }

    @ViewBuilder
    func swatch<V: View>(_ f: BGFill, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.bg.fill == f ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: model.bg.fill == f ? 3 : 1))
            .onTapGesture { model.bg.fill = f; model.bg.enabled = true }
    }
}
