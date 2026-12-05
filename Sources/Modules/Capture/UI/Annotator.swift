import AppKit
import Combine
import SwiftUI
import XCastKit

final class CanvasView: NSView, NSTextFieldDelegate {
    let renderer: AnnotationRenderer, model: EditorModel, imageScale: CGFloat
    var state = EditorState() { didSet { if liveIndex == nil { needsDisplay = true } } }
    var undoStack: [EditorState] = [], redoStack: [EditorState] = [], savedState = EditorState()
    var dirty: Bool { state != savedState }
    var onEdit: ((Bool) -> Void)?
    var cancellables: Set<AnyCancellable> = []
    var viewScale: CGFloat = 1, viewOffset: CGPoint = .zero
    var drawingIndex: Int?, lastPoint: CGPoint = .zero, pendingCrop: CGRect?, cropStart: CGPoint?
    var textField: NSTextField?, editingTextIndex: Int?, editingTextOrigin: CGPoint = .zero
    var lastNudgeTime: CFAbsoluteTime = 0, lastNudgeIndex: Int?
    var selectedIndex: Int? { didSet { model.hasSelection = selectedIndex != nil; needsDisplay = true } }
    var dragMode: DragMode = .none { didSet { liveModeChanged() } }
    let contentLayer = CALayer(), baseLayer = CALayer()
    var overlay: CanvasOverlay!, liveView: CanvasOverlay!

    enum DragMode { case none, draw, move, handleStart, handleEnd, crop }

    init(image: CGImage, scale: CGFloat, model: EditorModel) {
        renderer = AnnotationRenderer(base: image); self.model = model; self.imageScale = max(1, scale)
        super.init(frame: .zero)
        setupLayers()
        model.canvas = self
        model.$color.dropFirst().sink { [weak self] c in self?.applyToSelection { $0.color = c } }.store(in: &cancellables)
        model.$lineWidth.dropFirst().sink { [weak self] w in self?.applyToSelection { $0.lineWidth = w } }.store(in: &cancellables)
        model.$fontSize.dropFirst().sink { [weak self] s in self?.applyToSelection { if $0.tool == .text || $0.tool == .counter { $0.fontSize = s } } }.store(in: &cancellables)
        model.$tool.dropFirst().sink { [weak self] t in
            guard let self else { return }
            self.commitText()
            if t != .select { self.selectedIndex = nil }
            self.pendingCrop = t == .crop ? (self.state.crop ?? self.renderer.imageRect) : nil
            self.model.cropPending = t == .crop
            self.window?.invalidateCursorRects(for: self)
            self.needsDisplay = true
        }.store(in: &cancellables)
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var wantsUpdateLayer: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var isEditingText: Bool { textField != nil }
    var isCropping: Bool { model.tool == .crop }
    var contentRect: CGRect { state.crop ?? renderer.imageRect }
    func cancelCrop() { pendingCrop = nil; model.cropPending = false; model.tool = .select }
    override func resetCursorRects() { addCursorRect(bounds, cursor: model.tool == .select ? .arrow : (model.tool == .text ? .iBeam : .crosshair)) }
    func notifyChange(immediate: Bool) { if dirty { onEdit?(immediate) } }
    func markClean() { savedState = state }
    func syncUndo() { model.canUndo = !undoStack.isEmpty; model.canRedo = !redoStack.isEmpty }
    func toImage(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - viewOffset.x) / viewScale, y: (p.y - viewOffset.y) / viewScale) }
    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * viewScale + viewOffset.x, y: p.y * viewScale + viewOffset.y) }

    func applyToSelection(_ f: (inout Annotation) -> Void) {
        guard let i = selectedIndex, state.annotations.indices.contains(i) else { return }
        pushUndo(); f(&state.annotations[i]); notifyChange(immediate: false)
    }

    func pushUndo() {
        lastNudgeIndex = nil; undoStack.append(state)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll(); syncUndo()
    }

    func undo() {
        commitText()
        guard let s = undoStack.popLast() else { return }
        redoStack.append(state); state = s; selectedIndex = nil; syncUndo(); notifyChange(immediate: true)
    }

    func redo() {
        guard let s = redoStack.popLast() else { return }
        undoStack.append(state); state = s; selectedIndex = nil; syncUndo(); notifyChange(immediate: true)
    }

    func updateTransform() {
        let doc = model.tool == .crop ? renderer.imageRect : contentRect
        let avail = CGSize(width: max(10, bounds.width - 48), height: max(10, bounds.height - 48))
        viewScale = min(avail.width / doc.width, avail.height / doc.height, 1 / imageScale)
        if viewScale <= 0 { viewScale = 1 }
        let size = CGSize(width: doc.width * viewScale, height: doc.height * viewScale)
        viewOffset = CGPoint(x: (bounds.width - size.width) / 2 - doc.minX * viewScale, y: (bounds.height - size.height) / 2 - doc.minY * viewScale)
    }

    func setupLayers() {
        wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        baseLayer.contents = (renderer.surface as Any?) ?? renderer.base
        baseLayer.contentsGravity = .resize; baseLayer.minificationFilter = .trilinear; baseLayer.anchorPoint = .zero
        contentLayer.masksToBounds = true; contentLayer.anchorPoint = .zero; contentLayer.backgroundColor = CanvasView.checker
        contentLayer.addSublayer(baseLayer); layer?.addSublayer(contentLayer)
        overlay = CanvasOverlay(canvas: self); overlay.autoresizingMask = [.width, .height]; addSubview(overlay)
        liveView = CanvasOverlay(canvas: self, live: true); liveView.isHidden = true; addSubview(liveView)
    }

    override func updateLayer() { layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor; syncLayers(); overlay.needsDisplay = true }
    override func layout() { super.layout(); overlay.frame = bounds; needsDisplay = true }

    static let checker: CGColor = {
        let img = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { r in
            NSColor.white.setFill(); r.fill(); NSColor(white: 0.9, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 10, height: 10).fill(); NSRect(x: 10, y: 10, width: 10, height: 10).fill(); return true
        }
        return NSColor(patternImage: img).cgColor
    }()

    func syncLayers() {
        updateTransform()
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let content = model.tool == .crop ? renderer.imageRect : contentRect
        contentLayer.frame = CGRect(x: content.minX * viewScale + viewOffset.x, y: content.minY * viewScale + viewOffset.y,
                                    width: content.width * viewScale, height: content.height * viewScale)
        baseLayer.frame = CGRect(x: -content.minX * viewScale, y: -content.minY * viewScale,
                                 width: renderer.imageRect.width * viewScale, height: renderer.imageRect.height * viewScale)
    }

    var liveIndex: Int? {
        let i: Int? = switch dragMode { case .draw: drawingIndex; case .move, .handleStart, .handleEnd: selectedIndex; default: nil }
        guard let i, state.annotations.indices.contains(i), state.annotations[i].tool != .spotlight else { return nil }
        return i
    }

    func liveModeChanged() {
        guard overlay != nil else { return }
        liveView.isHidden = liveIndex == nil
        if liveIndex != nil { updateLive() }
        overlay.needsDisplay = true
    }

    func updateLive() {
        guard let i = liveIndex else { return }
        let a = state.annotations[i], pad = a.lineWidth * 3 + 14 / viewScale, r = a.bounds.insetBy(dx: -pad, dy: -pad)
        let v = CGRect(x: r.minX * viewScale + viewOffset.x, y: r.minY * viewScale + viewOffset.y,
                       width: r.width * viewScale, height: r.height * viewScale).integral.intersection(bounds)
        if v.isNull || v.isEmpty { liveView.isHidden = true; return }
        liveView.isHidden = false
        if liveView.frame != v { liveView.frame = v }
        liveView.needsDisplay = true
    }

    func drawLive(_ ctx: CGContext, origin: CGPoint) {
        guard let i = liveIndex else { return }
        let a = state.annotations[i]
        ctx.saveGState()
        ctx.translateBy(x: viewOffset.x - origin.x, y: viewOffset.y - origin.y); ctx.scaleBy(x: viewScale, y: viewScale)
        ctx.saveGState(); ctx.clip(to: model.tool == .crop ? renderer.imageRect : contentRect); renderer.drawSingle(a, ctx); ctx.restoreGState()
        if i == selectedIndex, model.tool == .select { drawSelectionBox(ctx, for: a) }
        ctx.restoreGState()
    }

    func drawOverlay(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: viewOffset.x, y: viewOffset.y); ctx.scaleBy(x: viewScale, y: viewScale)
        let cropping = model.tool == .crop, content = cropping ? renderer.imageRect : contentRect
        ctx.saveGState(); ctx.clip(to: content)
        var skip = Set<Int>()
        if let e = editingTextIndex { skip.insert(e) }
        if let l = liveIndex { skip.insert(l) }
        renderer.renderOverlay(ctx, annotations: state.annotations, doc: content, skip: skip)
        ctx.restoreGState()
        if let i = selectedIndex, i != liveIndex, state.annotations.indices.contains(i), model.tool == .select { drawSelectionBox(ctx, for: state.annotations[i]) }
        if cropping, let c = pendingCrop {
            let hair = 1 / viewScale
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor); ctx.addRect(renderer.imageRect); ctx.addRect(c); ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(hair * 1.5); ctx.stroke(c)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor); ctx.setLineWidth(hair)
            for k in 1...2 {
                let x = c.minX + c.width * CGFloat(k) / 3, y = c.minY + c.height * CGFloat(k) / 3
                ctx.move(to: CGPoint(x: x, y: c.minY)); ctx.addLine(to: CGPoint(x: x, y: c.maxY))
                ctx.move(to: CGPoint(x: c.minX, y: y)); ctx.addLine(to: CGPoint(x: c.maxX, y: y))
            }
            ctx.strokePath()
            NSAttributedString(string: " \(Int(c.width)) × \(Int(c.height)) ", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12 * hair, weight: .medium),
                .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7),
            ]).draw(at: CGPoint(x: c.minX + 6 * hair, y: c.minY + 6 * hair))
        }
        ctx.restoreGState()
    }

    private func drawSelectionBox(_ ctx: CGContext, for a: Annotation) {
        let hair = 1 / viewScale
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor); ctx.setLineWidth(hair * 1.5)
        ctx.setLineDash(phase: 0, lengths: [4 * hair, 3 * hair]); ctx.stroke(a.bounds.insetBy(dx: -4 * hair, dy: -4 * hair))
        ctx.setLineDash(phase: 0, lengths: [])
        if a.tool.isTwoPoint {
            for p in [a.start, a.end] {
                let r = CGRect(x: p.x - 5 * hair, y: p.y - 5 * hair, width: 10 * hair, height: 10 * hair)
                ctx.setFillColor(NSColor.white.cgColor); ctx.fillEllipse(in: r)
                ctx.setStrokeColor(NSColor.controlAccentColor.cgColor); ctx.setLineWidth(1.5 * hair); ctx.strokeEllipse(in: r)
            }
        }
    }

    func renderFinal() -> CGImage? {
        commitText()
        let content = contentRect
        guard let ctx = makeContext(width: Int(content.width), height: Int(content.height)) else { return nil }
        ctx.translateBy(x: 0, y: content.height); ctx.scaleBy(x: 1, y: -1); ctx.translateBy(x: -content.minX, y: -content.minY)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        renderer.render(ctx, annotations: state.annotations, content: content)
        NSGraphicsContext.restoreGraphicsState()
        let out = ctx.makeImage()
        MainThread.next { malloc_zone_pressure_relief(nil, 0) }
        return out
    }
}
