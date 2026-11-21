import AppKit
import SwiftUI
import Combine
import XCastKit

extension CanvasView {
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = toImage(convert(e.locationInWindow, from: nil))
        lastPoint = p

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
            notifyChange(immediate: true)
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
        notifyChange(immediate: true)
    }

    func constrain(_ s: CGPoint, _ p: CGPoint, lineOnly: Bool) -> CGPoint {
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

    func applyCrop() {
        guard let c = pendingCrop else { return }
        pushUndo()
        state.crop = c == renderer.imageRect ? nil : c
        pendingCrop = nil
        model.cropPending = false
        model.tool = .select
        notifyChange(immediate: true)
    }

    func resetCrop() {
        pushUndo()
        state.crop = nil
        pendingCrop = renderer.imageRect
        needsDisplay = true
        notifyChange(immediate: true)
    }
}
