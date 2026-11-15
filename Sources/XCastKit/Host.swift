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
    /// Shows (or clears, with nil) a module's live status in XCast's menu bar item.
    /// Cheap to call often: XCast only redraws when the visible status changes.
    nonisolated(unsafe) public static var setMenuBarStatus: (_ moduleID: String, _ status: MenuBarStatus?) -> Void = { _, _ in }
    /// Call when the user invokes something that needs a permission that isn't granted yet.
    /// Shows the system prompt if macOS can still ask, otherwise explains and opens the
    /// Permissions page. Never call this from `start()`.
    nonisolated(unsafe) public static var requestPermission: (_ permission: Permission, _ moduleName: String) -> Void = { p, _ in
        MainActor.assumeIsolated { p.request() }
    }
    /// Opens the Permissions page in Settings.
    nonisolated(unsafe) public static var openPermissions: () -> Void = {}
}
