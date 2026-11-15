import AppKit

/// Windows that are part of XCast's capture UI: the selection overlay, countdown, toasts, Quick
/// Access cards, recording border and controls. Screenshots and recordings leave these out and
/// include every other XCast window (Settings, the launcher, pins, the annotator, dashboards…),
/// the way they'd include any other app's windows.
public enum CaptureChrome {
    public static let identifier = NSUserInterfaceItemIdentifier("xcast.capture-chrome")

    @MainActor
    public static func mark(_ window: NSWindow) {
        window.identifier = identifier
    }

    /// Window numbers of every capture-UI window XCast has right now.
    @MainActor
    public static func windowNumbers() -> Set<CGWindowID> {
        var out = Set<CGWindowID>()
        for w in NSApp.windows where w.identifier == identifier && w.windowNumber > 0 {
            out.insert(CGWindowID(w.windowNumber))
        }
        return out
    }
}
