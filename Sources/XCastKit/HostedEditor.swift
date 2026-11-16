import AppKit

@MainActor
public final class HostedEditor {
    public let title: String
    public let preferredSize: CGSize
    public let contentView: NSView
    public let footerHints: [FooterHint]
    private let focusContent: () -> Void
    private let consumeKey: (NSEvent) -> Bool
    private let consumeEscape: () -> Bool
    private let onClose: () -> Void
    public private(set) var isClosed = false

    public struct FooterHint: Sendable {
        public let keys: String
        public let label: String
        public init(keys: String, label: String) {
            self.keys = keys
            self.label = label
        }
    }

    public init(title: String, preferredSize: CGSize, contentView: NSView, footerHints: [FooterHint],
                focus: @escaping () -> Void, handleKey: @escaping (NSEvent) -> Bool,
                handleEscape: @escaping () -> Bool, didClose: @escaping () -> Void) {
        self.title = title
        self.preferredSize = preferredSize
        self.contentView = contentView
        self.footerHints = footerHints
        self.focusContent = focus
        self.consumeKey = handleKey
        self.consumeEscape = handleEscape
        self.onClose = didClose
    }

    public func focus() { focusContent() }
    public func handleKey(_ event: NSEvent) -> Bool { consumeKey(event) }
    public func handleEscape() -> Bool { consumeEscape() }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        onClose()
    }
}
