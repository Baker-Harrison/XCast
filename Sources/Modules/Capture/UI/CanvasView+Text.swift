import AppKit

extension CanvasView {
    func beginText(at p: CGPoint, editing index: Int?) {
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
        notifyChange(immediate: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) || sel == #selector(NSResponder.cancelOperation(_:)) {
            commitText()
            return true
        }
        return false
    }

    override func keyDown(with e: NSEvent) {
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 51, 117:
            if let i = selectedIndex, state.annotations.indices.contains(i) {
                pushUndo()
                state.annotations.remove(at: i)
                selectedIndex = nil
                notifyChange(immediate: true)
            }
        case 36, 76:
            if model.tool == .crop { applyCrop() }
        case 123, 124, 125, 126:
            guard let i = selectedIndex, state.annotations.indices.contains(i) else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if lastNudgeIndex != i || now - lastNudgeTime > 0.6 { pushUndo() }
            lastNudgeIndex = i
            lastNudgeTime = now
            let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
            switch e.keyCode {
            case 123: state.annotations[i].offset(-step, 0)
            case 124: state.annotations[i].offset(step, 0)
            case 125: state.annotations[i].offset(0, step)
            default: state.annotations[i].offset(0, -step)
            }
            notifyChange(immediate: false)
        default:
            if e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let t = Tool.allCases.first(where: { $0.shortcut == chars }) {
                model.tool = t
            } else {
                super.keyDown(with: e)
            }
        }
    }
}
