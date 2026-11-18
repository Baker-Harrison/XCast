import AppKit
import SwiftUI
import XCastKit

final class SubmittingTextView: NSTextView {
    var onSubmit: () -> Void = {}
    var onAttachments: (NSPasteboard) -> Bool = { _ in false }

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
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if Self.carriesAttachments(NSPasteboard.general), onAttachments(.general) { return }
        pasteAsPlainText(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.carriesAttachments(sender.draggingPasteboard), onAttachments(sender.draggingPasteboard) { return true }
        return super.performDragOperation(sender)
    }

    static func carriesAttachments(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        return types.contains(.fileURL) || ((types.contains(.png) || types.contains(.tiff)) && !types.contains(.string))
    }
}

struct ComposerTextView: NSViewRepresentable {
    let text: String
    @Binding var height: CGFloat
    var focusRequest: Int
    var cursorRequest: (token: Int, location: Int)?
    var font: NSFont = .systemFont(ofSize: 14)
    var minimumHeight: CGFloat = 22
    var maximumHeight: CGFloat = 220
    var onChange: (String, Int) -> Void
    var onSubmit: () -> Void
    var onAttachments: (NSPasteboard) -> Bool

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
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 0, height: 1)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.string = text
        textView.setAccessibilityLabel("Message")
        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }
        textView.onSubmit = onSubmit
        textView.onAttachments = onAttachments
        coordinator.isApplying = true
        defer { coordinator.isApplying = false }
        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            coordinator.measure()
        }
        if let cursorRequest, coordinator.lastCursorToken != cursorRequest.token {
            coordinator.lastCursorToken = cursorRequest.token
            textView.setSelectedRange(NSRange(location: min(cursorRequest.location, (textView.string as NSString).length), length: 0))
        }
        if coordinator.lastFocusRequest != focusRequest {
            coordinator.lastFocusRequest = focusRequest
            MainThread.next { textView.window?.makeFirstResponder(textView) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        weak var textView: SubmittingTextView?
        var lastFocusRequest = -1
        var lastCursorToken = -1
        var isApplying = false

        init(_ parent: ComposerTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            report()
            measure()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            report()
        }

        private func report() {
            guard let textView, !isApplying else { return }
            parent.onChange(textView.string, textView.selectedRange().location)
        }

        func measure() {
            guard let textView, let container = textView.textContainer, let layout = textView.layoutManager else { return }
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container).height + textView.textContainerInset.height * 2
            let clamped = min(parent.maximumHeight, max(parent.minimumHeight, ceil(used)))
            if abs(parent.height - clamped) > 0.5 { parent.height = clamped }
        }
    }
}
