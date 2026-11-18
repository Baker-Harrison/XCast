import AppKit
import SwiftUI
import XCastKit

final class SubmittingTextView: NSTextView {
    var onSubmit: () -> Void = {}
    var onEscape: () -> Bool = { false }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.shift, .option, .control, .command])
        if event.keyCode == 36 || event.keyCode == 76 {
            if flags.isEmpty || flags == .command {
                onSubmit()
                return
            }
            if flags == .shift || flags == .option {
                insertNewlineIgnoringFieldEditor(nil)
                return
            }
        }
        if event.keyCode == 53, onEscape() { return }
        super.keyDown(with: event)
    }
}

struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var focusRequest: Int
    var onSubmit: () -> Void
    var onEscape: () -> Bool = { false }
    var font: NSFont = .systemFont(ofSize: 14)
    var minimumHeight: CGFloat = ComposerTextView.minimumHeight

    static let minimumHeight: CGFloat = 46
    static let maximumHeight: CGFloat = 240

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        let textView = SubmittingTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = font
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.onSubmit = onSubmit
        textView.onEscape = onEscape
        textView.string = text
        textView.setAccessibilityLabel("Message")
        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.onSubmit = onSubmit
        textView.onEscape = onEscape
        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            context.coordinator.measure()
        }
        if context.coordinator.lastFocusRequest != focusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            MainThread.next { textView.window?.makeFirstResponder(textView) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        weak var textView: SubmittingTextView?
        var lastFocusRequest = -1

        init(_ parent: ComposerTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            parent.text = textView.string
            measure()
        }

        func measure() {
            guard let textView, let container = textView.textContainer, let layout = textView.layoutManager else { return }
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container).height + textView.textContainerInset.height * 2
            let clamped = min(ComposerTextView.maximumHeight, max(parent.minimumHeight, ceil(used)))
            if abs(parent.height - clamped) > 0.5 { parent.height = clamped }
        }
    }
}
