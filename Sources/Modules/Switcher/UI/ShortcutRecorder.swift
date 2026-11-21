import AppKit
import SwiftUI

final class RecorderView: NSView {
    enum Mode { case key, modifiersOnly }
    var mode: Mode = .key
    var combo = KeyCombo.unset { didSet { needsDisplay = true } }
    var modifiers: NSEvent.ModifierFlags = [] { didSet { needsDisplay = true } }
    var onChange: ((KeyCombo, NSEvent.ModifierFlags) -> Void)?
    var allowModifiersInKey = true
    var onRecordingChanged: ((Bool) -> Void)?
    private var recording = false { didSet { needsDisplay = true; onRecordingChanged?(recording) } }
    private var pendingModifiers: NSEvent.ModifierFlags = []
    private var maxModifiers: NSEvent.ModifierFlags = []

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 110, height: 24) }

    override func mouseDown(with event: NSEvent) {
        if recording { _ = window?.makeFirstResponder(nil); return }
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        recording = true
        pendingModifiers = []
        maxModifiers = []
        return true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil && recording { recording = false }
        super.viewWillMove(toWindow: newWindow)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { return super.keyDown(with: event) }
        if mode == .modifiersOnly { NSSound.beep(); return }
        if event.keyCode == KeyCode.delete && event.modifierFlags.intersection(KeyCombo.relevantModifiers).isEmpty && combo.isSet {
            combo = .unset
        } else {
            var flags = event.modifierFlags.intersection(KeyCombo.relevantModifiers)
            if KeyCombo.specialKeys[Int(event.keyCode)] != nil { flags.remove(.function) }
            combo = KeyCombo(keyCode: event.keyCode, modifiers: allowModifiersInKey ? flags.rawValue : 0)
        }
        onChange?(combo, modifiers)
        window?.makeFirstResponder(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording && event.type == .keyDown { keyDown(with: event); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard recording, mode == .modifiersOnly else { return }
        let flags = event.modifierFlags.intersection(KeyCombo.relevantModifiers)
        if flags.isEmpty {
            if !maxModifiers.isEmpty {
                modifiers = maxModifiers
                onChange?(combo, modifiers)
                window?.makeFirstResponder(nil)
            }
        } else {
            maxModifiers.formUnion(flags)
            pendingModifiers = flags
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()
        let text: String
        if recording {
            text = mode == .modifiersOnly ? (maxModifiers.isEmpty ? "Press modifiers…" : KeyCombo.modifierSymbols(maxModifiers)) : "Press a key…"
        } else {
            text = mode == .modifiersOnly ? (modifiers.isEmpty ? "None" : KeyCombo.modifierSymbols(modifiers)) : combo.display
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: recording ? NSColor.controlAccentColor : NSColor.labelColor,
        ]
        let s = NSAttributedString(string: text, attributes: attrs)
        let size = s.size()
        s.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

struct KeyRecorder: NSViewRepresentable {
    @Binding var combo: KeyCombo
    var allowModifiers = true
    @EnvironmentObject var taps: EventTaps

    func makeNSView(context: Context) -> RecorderView {
        let v = RecorderView()
        v.mode = .key
        v.allowModifiersInKey = allowModifiers
        v.onRecordingChanged = { [taps] in taps.paused = $0 }
        v.combo = combo
        v.onChange = { c, _ in combo = c }
        return v
    }

    func updateNSView(_ v: RecorderView, context: Context) {
        v.combo = combo
        v.onChange = { c, _ in combo = c }
    }
}

struct ModifierRecorder: NSViewRepresentable {
    @Binding var modifiers: UInt
    @EnvironmentObject var taps: EventTaps

    func makeNSView(context: Context) -> RecorderView {
        let v = RecorderView()
        v.mode = .modifiersOnly
        v.onRecordingChanged = { [taps] in taps.paused = $0 }
        v.modifiers = NSEvent.ModifierFlags(rawValue: modifiers)
        v.onChange = { _, m in modifiers = m.rawValue }
        return v
    }

    func updateNSView(_ v: RecorderView, context: Context) {
        v.modifiers = NSEvent.ModifierFlags(rawValue: modifiers).intersection(KeyCombo.relevantModifiers)
        v.onChange = { _, m in modifiers = m.rawValue }
    }
}
