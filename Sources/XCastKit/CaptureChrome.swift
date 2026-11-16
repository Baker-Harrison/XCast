import AppKit

public enum CaptureChrome {
    public static let identifier = NSUserInterfaceItemIdentifier("xcast.capture-chrome")

    @MainActor
    public static func mark(_ window: NSWindow) {
        window.identifier = identifier
    }

    @MainActor
    public static func windowNumbers() -> Set<CGWindowID> {
        var out = Set<CGWindowID>()
        for w in NSApp.windows where w.identifier == identifier && w.windowNumber > 0 {
            out.insert(CGWindowID(w.windowNumber))
        }
        return out
    }
}
