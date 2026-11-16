import AppKit

@MainActor
public protocol XCastHosting: AnyObject {
    func openSettings(_ moduleID: String?)
    func openPermissions()
    func showHUD(_ message: String, symbol: String)
    func showLauncher()
    func presentEditor(_ editor: HostedEditor)
    func dismissEditor(_ editor: HostedEditor)
    func previousApp() -> NSRunningApplication?
    func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String)
    func isMenuBarStatusVisible(_ moduleID: String) -> Bool
    func requestPermission(_ permission: Permission, for moduleName: String)
}

@MainActor
public enum XCastHost {
    public private(set) static var current: XCastHosting = DetachedHost()

    public static func install(_ host: XCastHosting) {
        current = host
    }

    public static func openSettings(_ moduleID: String?) { current.openSettings(moduleID) }
    public static func openPermissions() { current.openPermissions() }
    public static func showHUD(_ message: String, _ symbol: String) { current.showHUD(message, symbol: symbol) }
    public static func showLauncher() { current.showLauncher() }
    public static func presentEditor(_ editor: HostedEditor) { current.presentEditor(editor) }
    public static func dismissEditor(_ editor: HostedEditor) { current.dismissEditor(editor) }
    public static func previousApp() -> NSRunningApplication? { current.previousApp() }
    public static func setMenuBarStatus(_ moduleID: String, _ status: MenuBarStatus?) { current.setMenuBarStatus(status, for: moduleID) }
    public static func isMenuBarStatusVisible(_ moduleID: String) -> Bool { current.isMenuBarStatusVisible(moduleID) }
    public static func requestPermission(_ permission: Permission, _ moduleName: String) {
        current.requestPermission(permission, for: moduleName)
    }

    public nonisolated static let menuBarVisibilityChanged = Notification.Name("XCastMenuBarVisibilityChanged")
}

@MainActor
final class DetachedHost: XCastHosting {
    func openSettings(_ moduleID: String?) {}
    func openPermissions() {}
    func showHUD(_ message: String, symbol: String) {}
    func showLauncher() {}
    func presentEditor(_ editor: HostedEditor) {}
    func dismissEditor(_ editor: HostedEditor) {}
    func previousApp() -> NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
    func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String) {}
    func isMenuBarStatusVisible(_ moduleID: String) -> Bool { true }
    func requestPermission(_ permission: Permission, for moduleName: String) { permission.request() }
}
