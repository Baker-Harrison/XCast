import AppKit
import XCastKit

final class CanvasView: NSView, NSTextFieldDelegate {
    let renderer: AnnotationRenderer, model: EditorModel, imageScale: CGFloat
    var state = EditorState() { didSet { needsDisplay = true } }
    var undoStack: [EditorState] = [], redoStack: [EditorState] = [], savedState = EditorState()
    var savingState: EditorState?
    var dirty: Bool { savingState != nil || state != savedState || model.saveFailed }
    var onEdit: ((Bool) -> Void)?, pendingCrop: CGRect?, textField: NSTextField?, editingTextIndex: Int?, editingTextOrigin: CGPoint = .zero
    var selectedIndex: Int? { didSet { needsDisplay = true } }
    private var viewScale: CGFloat = 1, viewOffset: CGPoint = .zero, drawingIndex: Int?, lastPoint: CGPoint = .zero, cropStart: CGPoint?, lastNudgeTime: CFAbsoluteTime = 0, lastNudgeIndex: Int?, dragMode: DragMode = .none
    private enum DragMode { case none, draw, move, handleStart, handleEnd, crop }

    init(image: CGImage, scale: CGFloat, model: EditorModel) {
        renderer = AnnotationRenderer(base: image); self.model = model; imageScale = max(1, scale)
        super.init(frame: .zero); model.canvas = self
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var isEditingText: Bool { textField != nil }
    var isCropping: Bool { model.tool == .crop }
    var contentRect: CGRect { state.crop ?? renderer.imageRect }
    func cancelCrop() { pendingCrop = nil; model.cropPending = false; model.tool = .select }
    override func resetCursorRects() { addCursorRect(bounds, cursor: model.tool == .select ? .arrow : (model.tool == .text ? .iBeam : .crosshair)) }
    func notifyChange(immediate: Bool) { if dirty { onEdit?(immediate) } }
    func markClean() { savedState = state }
    func syncUndo() { model.canUndo = !undoStack.isEmpty; model.canRedo = !redoStack.isEmpty }
    private func toImage(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - viewOffset.x) / viewScale, y: (p.y - viewOffset.y) / viewScale) }
    private func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * viewScale + viewOffset.x, y: p.y * viewScale + viewOffset.y) }

    func toolChanged(_ t: Tool) {
        commitText(); if t != .select { selectedIndex = nil }
        pendingCrop = t == .crop ? (state.crop ?? renderer.imageRect) : nil; model.cropPending = t == .crop
        window?.invalidateCursorRects(for: self); needsDisplay = true
    }
    func applyToSelection(_ f: (inout Annotation) -> Void) { guard let i = selectedIndex, state.annotations.indices.contains(i) else { return }; pushUndo(); f(&state.annotations[i]); notifyChange(immediate: false) }
    func pushUndo() { lastNudgeIndex = nil; undoStack.append(state); if undoStack.count > 200 { undoStack.removeFirst() }; redoStack.removeAll(); syncUndo() }
    func undo() { commitText(); guard let s = undoStack.popLast() else { return }; redoStack.append(state); state = s; selectedIndex = nil; syncUndo(); notifyChange(immediate: true) }
    func redo() { guard let s = redoStack.popLast() else { return }; undoStack.append(state); state = s; selectedIndex = nil; syncUndo(); notifyChange(immediate: true) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let doc = model.tool == .crop ? renderer.imageRect : contentRect, avail = CGSize(width: max(10, bounds.width - 48), height: max(10, bounds.height - 48))
        viewScale = max(0.01, min(avail.width / doc.width, avail.height / doc.height, 1 / imageScale))
        viewOffset = CGPoint(x: (bounds.width - doc.width * viewScale) / 2 - doc.minX * viewScale, y: (bounds.height - doc.height * viewScale) / 2 - doc.minY * viewScale)
        ctx.setFillColor(NSColor.underPageBackgroundColor.cgColor); ctx.fill(bounds)
        ctx.saveGState(); ctx.translateBy(x: viewOffset.x, y: viewOffset.y); ctx.scaleBy(x: viewScale, y: viewScale)
        ctx.saveGState(); ctx.clip(to: doc); ctx.setFillColor(NSColor.white.cgColor); ctx.fill(doc)
        renderer.render(ctx, annotations: state.annotations, content: doc, skipIndex: editingTextIndex); ctx.restoreGState()
        let hair = 1 / viewScale
        if let i = selectedIndex, state.annotations.indices.contains(i), model.tool == .select {
            let a = state.annotations[i]
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor); ctx.setLineWidth(hair * 1.5); ctx.setLineDash(phase: 0, lengths: [4 * hair, 3 * hair])
            ctx.stroke(a.bounds.insetBy(dx: -4 * hair, dy: -4 * hair)); ctx.setLineDash(phase: 0, lengths: [])
            if a.tool.isTwoPoint {
                for p in [a.start, a.end] {
                    let r = CGRect(x: p.x - 5 * hair, y: p.y - 5 * hair, width: 10 * hair, height: 10 * hair)
                    ctx.setFillColor(NSColor.white.cgColor); ctx.fillEllipse(in: r); ctx.setStrokeColor(NSColor.controlAccentColor.cgColor); ctx.setLineWidth(1.5 * hair); ctx.strokeEllipse(in: r)
                }
            }
        }
        if model.tool == .crop, let c = pendingCrop {
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor); ctx.addRect(renderer.imageRect); ctx.addRect(c); ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(hair * 1.5); ctx.stroke(c)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor); ctx.setLineWidth(hair)
            for k in 1...2 {
                let x = c.minX + c.width * CGFloat(k) / 3, y = c.minY + c.height * CGFloat(k) / 3
                ctx.move(to: CGPoint(x: x, y: c.minY)); ctx.addLine(to: CGPoint(x: x, y: c.maxY)); ctx.move(to: CGPoint(x: c.minX, y: y)); ctx.addLine(to: CGPoint(x: c.maxX, y: y))
            }
            ctx.strokePath()
            NSAttributedString(string: " \(Int(c.width)) × \(Int(c.height)) ", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12 * hair, weight: .medium), .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7)]).draw(at: CGPoint(x: c.minX + 6 * hair, y: c.minY + 6 * hair))
        }
        ctx.restoreGState()
    }

    func renderFinal() -> CGImage? {
        commitText(); let content = contentRect; guard let ctx = makeContext(width: Int(content.width), height: Int(content.height)) else { return nil }
        ctx.translateBy(x: 0, y: content.height); ctx.scaleBy(x: 1, y: -1); ctx.translateBy(x: -content.minX, y: -content.minY)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        renderer.render(ctx, annotations: state.annotations, content: content); NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); let p = toImage(convert(e.locationInWindow, from: nil)); lastPoint = p
        if textField != nil { commitText(); return }
        switch model.tool {
        case .select:
            if let i = selectedIndex, state.annotations.indices.contains(i), state.annotations[i].tool.isTwoPoint {
                let a = state.annotations[i]
                if hypot(p.x - a.start.x, p.y - a.start.y) < 9 / viewScale { pushUndo(); dragMode = .handleStart; return }
                if hypot(p.x - a.end.x, p.y - a.end.y) < 9 / viewScale { pushUndo(); dragMode = .handleEnd; return }
            }
            if let i = state.annotations.indices.reversed().first(where: { state.annotations[$0].hitTest(p, tolerance: 6 / viewScale) }) {
                selectedIndex = i; if e.clickCount == 2, state.annotations[i].tool == .text { beginText(at: state.annotations[i].start, editing: i); return }
                pushUndo(); dragMode = .move
            } else { selectedIndex = nil; dragMode = .none }
        case .crop: cropStart = p; dragMode = .crop
        case .text:
            if let i = state.annotations.indices.reversed().first(where: { state.annotations[$0].tool == .text && state.annotations[$0].bounds.contains(p) }) { beginText(at: state.annotations[i].start, editing: i) }
            else { beginText(at: CGPoint(x: p.x, y: p.y - model.fontSize * 0.6), editing: nil) }
        case .counter:
            pushUndo(); var a = Annotation(tool: .counter, start: p, end: p, color: model.color, lineWidth: model.lineWidth)
            a.fontSize = model.fontSize; a.number = (state.annotations.filter { $0.tool == .counter }.map(\.number).max() ?? 0) + 1
            state.annotations.append(a); dragMode = .none; notifyChange(immediate: true)
        default:
            pushUndo(); var a = Annotation(tool: model.tool, start: p, end: p, color: model.color, lineWidth: model.lineWidth)
            if model.tool == .pen || model.tool == .highlighter { a.points = [p] }
            state.annotations.append(a); drawingIndex = state.annotations.count - 1; dragMode = .draw
        }
    }

    override func mouseDragged(with e: NSEvent) {
        var p = toImage(convert(e.locationInWindow, from: nil)); let shift = e.modifierFlags.contains(.shift)
        defer { lastPoint = p; needsDisplay = true }
        switch dragMode {
        case .draw:
            guard let i = drawingIndex else { return }; var a = state.annotations[i]
            if a.tool == .pen || a.tool == .highlighter { if shift, let f = a.points.first { a.points = [f, constrain(f, p, lineOnly: true)] } else { a.points.append(p) } }
            else { a.end = shift ? constrain(a.start, p, lineOnly: a.tool == .arrow || a.tool == .line) : p }
            state.annotations[i] = a
        case .move: if let i = selectedIndex { state.annotations[i].offset(p.x - lastPoint.x, p.y - lastPoint.y) }
        case .handleStart: if let i = selectedIndex { state.annotations[i].start = p }
        case .handleEnd: if let i = selectedIndex { state.annotations[i].end = p }
        case .crop:
            guard let s = cropStart else { return }
            p = CGPoint(x: min(max(p.x, 0), renderer.imageRect.maxX), y: min(max(p.y, 0), renderer.imageRect.maxY))
            if shift { p = constrain(s, p, lineOnly: false) }
            pendingCrop = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y)).integral
        case .none: break
        }
    }

    override func mouseUp(with e: NSEvent) {
        if dragMode == .draw, let i = drawingIndex, state.annotations.indices.contains(i) {
            let a = state.annotations[i]
            if a.tool != .pen, a.tool != .highlighter, hypot(a.end.x - a.start.x, a.end.y - a.start.y) < 3 { state.annotations.remove(at: i); undoStack.removeLast(); syncUndo() }
        }
        if dragMode == .crop, let c = pendingCrop, c.width < 4 || c.height < 4 { pendingCrop = renderer.imageRect }
        drawingIndex = nil; dragMode = .none; needsDisplay = true; notifyChange(immediate: true)
    }

    private func constrain(_ s: CGPoint, _ p: CGPoint, lineOnly: Bool) -> CGPoint {
        let dx = p.x - s.x, dy = p.y - s.y
        if lineOnly { let a = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4), l = hypot(dx, dy); return CGPoint(x: s.x + cos(a) * l, y: s.y + sin(a) * l) }
        let m = max(abs(dx), abs(dy)); return CGPoint(x: s.x + (dx < 0 ? -m : m), y: s.y + (dy < 0 ? -m : m))
    }

    func applyCrop() { guard let c = pendingCrop else { return }; pushUndo(); state.crop = c == renderer.imageRect ? nil : c; pendingCrop = nil; model.cropPending = false; model.tool = .select; notifyChange(immediate: true) }
    func resetCrop() { pushUndo(); state.crop = nil; pendingCrop = renderer.imageRect; needsDisplay = true; notifyChange(immediate: true) }

    func beginText(at p: CGPoint, editing index: Int?) {
        commitText(); editingTextIndex = index; editingTextOrigin = p
        let existing = index.map { state.annotations[$0] }, fontSize = (existing?.fontSize ?? model.fontSize) * viewScale, tf = NSTextField(string: existing?.text ?? ""), vp = toView(p)
        tf.font = .systemFont(ofSize: fontSize, weight: .bold); tf.textColor = existing?.color ?? model.color
        tf.isBordered = false; tf.drawsBackground = false; tf.focusRingType = .none; tf.isEditable = true; tf.cell?.wraps = false; tf.cell?.isScrollable = true; tf.delegate = self; tf.placeholderString = "Type text"
        tf.frame = NSRect(x: vp.x - 2, y: vp.y, width: max(200, bounds.width - vp.x - 10), height: fontSize * 1.35)
        addSubview(tf); window?.makeFirstResponder(tf); textField = tf; needsDisplay = true
    }

    func commitText() {
        guard let tf = textField else { return }; textField = nil; let text = tf.stringValue; tf.removeFromSuperview()
        if let i = editingTextIndex, state.annotations.indices.contains(i) {
            pushUndo(); if text.isEmpty { state.annotations.remove(at: i) } else { state.annotations[i].text = text }
        } else if !text.isEmpty {
            pushUndo(); var a = Annotation(tool: .text, start: editingTextOrigin, end: editingTextOrigin, color: model.color, lineWidth: model.lineWidth)
            a.text = text; a.fontSize = model.fontSize; state.annotations.append(a)
        }
        editingTextIndex = nil; window?.makeFirstResponder(self); needsDisplay = true; notifyChange(immediate: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) || sel == #selector(NSResponder.cancelOperation(_:)) { commitText(); return true }; return false
    }

    override func keyDown(with e: NSEvent) {
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 51, 117: if let i = selectedIndex, state.annotations.indices.contains(i) { pushUndo(); state.annotations.remove(at: i); selectedIndex = nil; notifyChange(immediate: true) }
        case 36, 76: if model.tool == .crop { applyCrop() }
        case 123...126:
            guard let i = selectedIndex, state.annotations.indices.contains(i) else { return }
            let now = CFAbsoluteTimeGetCurrent(); if lastNudgeIndex != i || now - lastNudgeTime > 0.6 { pushUndo() }; lastNudgeIndex = i; lastNudgeTime = now
            let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
            let d: (CGFloat, CGFloat) = switch e.keyCode { case 123: (-step, 0); case 124: (step, 0); case 125: (0, step); default: (0, -step) }
            state.annotations[i].offset(d.0, d.1); notifyChange(immediate: false)
        default:
            if e.modifierFlags.intersection([.command, .control, .option]).isEmpty, let t = Tool.allCases.first(where: { $0.spec.shortcut == chars }) { model.tool = t }
            else { super.keyDown(with: e) }
        }
    }
}
