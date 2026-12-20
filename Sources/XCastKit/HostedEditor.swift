import AppKit
import Combine

public enum EditorEscapeAction: Sendable, Equatable {
    case commitText, cancelCrop, confirmDiscard, exit
}

public enum EditorEscapePolicy {
    public static func action(isEditingText: Bool, isCropping: Bool, hasUnsavedChanges: Bool) -> EditorEscapeAction {
        if isEditingText { return .commitText }
        if isCropping { return .cancelCrop }
        return hasUnsavedChanges ? .confirmDiscard : .exit
    }
}

@MainActor
public final class HostedEditor: ObservableObject {
    public let title: String
    public let preferredSize: CGSize
    public let contentView: NSView
    public let footerHints: [FooterHint]
    public let showsFooter: Bool
    @Published public private(set) var isConfirmingDiscard = false
    private let focusContent: () -> Void
    private let consumeKey: (NSEvent) -> Bool
    private let respondToEscape: () -> EscapeResponse
    private let persistChanges: () -> Void
    private let onClose: () -> Void
    public private(set) var isClosed = false

    public enum EscapeResponse: Sendable, Equatable { case consumed, confirmDiscard, exit }

    public struct FooterHint: Sendable {
        public let keys: String
        public let label: String
        public init(keys: String, label: String) { self.keys = keys; self.label = label }
    }

    public init(title: String, preferredSize: CGSize, contentView: NSView, footerHints: [FooterHint],
                showsFooter: Bool = true,
                focus: @escaping () -> Void, handleKey: @escaping (NSEvent) -> Bool,
                handleEscape: @escaping () -> EscapeResponse, saveChanges: @escaping () -> Void,
                didClose: @escaping () -> Void) {
        self.title = title; self.preferredSize = preferredSize; self.contentView = contentView
        self.footerHints = footerHints; self.showsFooter = showsFooter
        self.focusContent = focus; self.consumeKey = handleKey; self.respondToEscape = handleEscape
        self.persistChanges = saveChanges; self.onClose = didClose
    }

    public var isAttachedToWindow: Bool { contentView.window != nil }
    public func focus() { focusContent() }
    public func handleKey(_ event: NSEvent) -> Bool { consumeKey(event) }
    public func saveChanges() { persistChanges() }
    public func keepEditing() { isConfirmingDiscard = false }

    public func requestExit() -> Bool {
        if isConfirmingDiscard { isConfirmingDiscard = false; return false }
        switch respondToEscape() {
        case .consumed: return false
        case .confirmDiscard: isConfirmingDiscard = true; return false
        case .exit: return true
        }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true; onClose()
    }
}
