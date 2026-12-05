import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCastKit

final class RecorderView: NSView {
    enum Mode { case key, modifiersOnly }
    var mode: Mode = .key
    var combo = KeyCombo.unset { didSet { needsDisplay = true } }
    var modifiers: NSEvent.ModifierFlags = [] { didSet { needsDisplay = true } }
    var onChange: ((KeyCombo, NSEvent.ModifierFlags) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?
    private var recording = false { didSet { needsDisplay = true; onRecordingChanged?(recording) } }
    private var maxModifiers: NSEvent.ModifierFlags = []

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 110, height: 24) }
    override func mouseDown(with event: NSEvent) { _ = window?.makeFirstResponder(recording ? nil : self) }
    override func becomeFirstResponder() -> Bool { recording = true; maxModifiers = []; return true }
    override func resignFirstResponder() -> Bool { recording = false; return true }
    override func viewWillMove(toWindow newWindow: NSWindow?) { if newWindow == nil && recording { recording = false }; super.viewWillMove(toWindow: newWindow) }

    override func keyDown(with event: NSEvent) {
        guard recording else { return super.keyDown(with: event) }
        let noMods = event.modifierFlags.intersection(KeyCombo.relevantModifiers).isEmpty
        if mode == .modifiersOnly {
            if event.keyCode == UInt16(kVK_Delete) && noMods {
                modifiers = []; onChange?(combo, modifiers); window?.makeFirstResponder(nil)
            } else { NSSound.beep() }
            return
        }
        if event.keyCode == UInt16(kVK_Delete) && noMods && combo.isSet {
            combo = .unset
        } else {
            var flags = event.modifierFlags.intersection(KeyCombo.relevantModifiers)
            if KeyNames.special[Int(event.keyCode)] != nil { flags.remove(.function) }
            combo = KeyCombo(keyCode: event.keyCode, modifiers: flags.rawValue)
        }
        onChange?(combo, modifiers); window?.makeFirstResponder(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording && event.type == .keyDown { keyDown(with: event); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard recording, mode == .modifiersOnly else { return }
        let flags = event.modifierFlags.intersection(KeyCombo.relevantModifiers)
        if flags.isEmpty {
            if !maxModifiers.isEmpty { modifiers = maxModifiers; onChange?(combo, modifiers); window?.makeFirstResponder(nil) }
        } else { maxModifiers.formUnion(flags); needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.controlBackgroundColor).setFill(); path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke(); path.lineWidth = 1; path.stroke()
        let text = recording
            ? (mode == .modifiersOnly ? (maxModifiers.isEmpty ? "Press modifiers…" : KeyCombo.modifierSymbols(maxModifiers)) : "Press a key…")
            : (mode == .modifiersOnly ? (modifiers.isEmpty ? "None" : KeyCombo.modifierSymbols(modifiers)) : combo.display)
        let s = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: recording ? NSColor.controlAccentColor : NSColor.labelColor])
        let size = s.size()
        s.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

struct ShortcutRecorderField: NSViewRepresentable {
    let mode: RecorderView.Mode
    @Binding var combo: KeyCombo
    @Binding var modifiers: UInt
    @EnvironmentObject var taps: EventTaps

    func makeNSView(context: Context) -> RecorderView {
        let v = RecorderView(); v.mode = mode
        v.onRecordingChanged = { [taps] in taps.paused = $0 }
        updateNSView(v, context: context)
        return v
    }

    func updateNSView(_ v: RecorderView, context: Context) {
        v.combo = combo
        v.modifiers = NSEvent.ModifierFlags(rawValue: modifiers).intersection(KeyCombo.relevantModifiers)
        v.onChange = { c, m in if mode == .key { combo = c } else { modifiers = m.rawValue } }
    }
}

struct KeyRecorder: View { @Binding var combo: KeyCombo; var body: some View { ShortcutRecorderField(mode: .key, combo: $combo, modifiers: .constant(0)) } }
struct ModifierRecorder: View { @Binding var modifiers: UInt; var body: some View { ShortcutRecorderField(mode: .modifiersOnly, combo: .constant(.unset), modifiers: $modifiers) } }
