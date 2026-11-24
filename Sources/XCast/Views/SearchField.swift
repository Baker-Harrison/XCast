import AppKit
import SwiftUI

final class SearchTextField: NSTextField {}

struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String

    func makeNSView(context: Context) -> SearchTextField {
        let field = SearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17, weight: .medium)
        field.textColor = .labelColor
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.placeholderAttributedString = attributedPlaceholder
        field.stringValue = text
        return field
    }

    func updateNSView(_ field: SearchTextField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text {
            field.stringValue = text
        }
        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = attributedPlaceholder
        }
    }

    private var attributedPlaceholder: NSAttributedString {
        NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.75),
            .font: NSFont.systemFont(ofSize: 17, weight: .regular)
        ])
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            if text.wrappedValue != field.stringValue {
                text.wrappedValue = field.stringValue
            }
        }
    }
}
