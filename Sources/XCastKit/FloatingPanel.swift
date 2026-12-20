import AppKit

public enum CaptureChrome {
    public static let identifier = NSUserInterfaceItemIdentifier("xcast.capture-chrome")

    @MainActor
    public static func mark(_ window: NSWindow) { window.identifier = identifier }

    @MainActor
    public static func windowNumbers() -> Set<CGWindowID> {
        Set(NSApp.windows.compactMap { $0.identifier == identifier && $0.windowNumber > 0 ? CGWindowID($0.windowNumber) : nil })
    }
}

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

@MainActor
public extension NSAnimationContext {
    static func animate(duration: TimeInterval, timing: CAMediaTimingFunctionName = .easeOut,
                        _ changes: () -> Void, completion: (@MainActor () -> Void)? = nil) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            changes()
            completion?()
            return
        }
        runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: timing)
            changes()
        }, completionHandler: {
            guard let completion else { return }
            MainActor.assumeIsolated { completion() }
        })
    }
}

@MainActor
public extension NSScreen {
    static var underCursor: NSScreen? {
        let point = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(point, $0.frame, false) } ?? main ?? screens.first
    }
}
