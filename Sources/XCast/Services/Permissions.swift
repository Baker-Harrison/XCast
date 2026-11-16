import AppKit
import ApplicationServices
import XCastKit

@MainActor
enum Permissions {
    /// Whether XCast may control other apps (needed for pasting, window
    /// management and snippet expansion).
    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Asks for Accessibility the same way everything else in XCast does: the system prompt
    /// once, then a note and the Permissions page.
    @discardableResult
    static func requestAccessibility() -> Bool {
        if AXIsProcessTrusted() { return true }
        XCastHost.requestPermission(.accessibility, "XCast")
        return false
    }
}
