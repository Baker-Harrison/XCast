import AppKit

/// What modules can ask of the XCast app. XCast fills these in at launch.
public enum XCastHost {
    /// Opens XCast Settings on a module's page (by module id), or on General with nil.
    nonisolated(unsafe) public static var openSettings: (String?) -> Void = { _ in }
    /// Shows the small floating confirmation XCast uses everywhere ("Copied", "Keeping your Mac awake").
    nonisolated(unsafe) public static var showHUD: (_ message: String, _ symbol: String) -> Void = { _, _ in }
    /// Opens the launcher.
    nonisolated(unsafe) public static var showLauncher: () -> Void = {}
    /// The app that was in front before the launcher opened. Launcher commands that act on
    /// "the current window" should target this app, since XCast itself may still be frontmost.
    nonisolated(unsafe) public static var previousApp: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    /// Opens the Permissions page in Settings.
    nonisolated(unsafe) public static var openPermissions: () -> Void = {}
}
