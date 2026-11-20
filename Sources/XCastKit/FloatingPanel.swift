import AppKit

extension NSPanel {
    @MainActor
    public static func floating(
        frame: NSRect,
        content: NSView? = nil,
        level: NSWindow.Level = .statusBar,
        collectionBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary],
        hasShadow: Bool = true,
        movableByBackground: Bool = false,
        ignoresMouseEvents: Bool = false,
        isCaptureChrome: Bool = false
    ) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = hasShadow
        panel.level = level
        panel.collectionBehavior = collectionBehavior
        panel.isMovableByWindowBackground = movableByBackground
        panel.ignoresMouseEvents = ignoresMouseEvents
        panel.contentView = content
        if isCaptureChrome { CaptureChrome.mark(panel) }
        return panel
    }
}
