import AppKit

@MainActor
public protocol XCastHosting: AnyObject {
    func openSettings(_ moduleID: String?)
    func openPermissions()
    func showHUD(_ message: String, symbol: String)
    func showLauncher()
    func refreshLauncherSearch()
    func openWorkspace(_ moduleID: String)
    func presentEditor(_ editor: HostedEditor)
    func dismissEditor(_ editor: HostedEditor)
    func previousApp() -> NSRunningApplication?
    func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String)
    func isMenuBarStatusVisible(_ moduleID: String) -> Bool
    func requestPermission(_ permission: Permission, for moduleName: String)
    func postNotification(title: String, body: String, identifier: String?)
}

public extension XCastHosting {
    func refreshLauncherSearch() {}
}

@MainActor
public struct ModuleContext {
    public let host: XCastHosting
    public let permissions: PermissionChecking
    public let preferences: PreferenceStore
    public let supportDirectory: URL

    public init(host: XCastHosting, permissions: PermissionChecking, preferences: PreferenceStore, supportDirectory: URL) {
        self.host = host; self.permissions = permissions; self.preferences = preferences; self.supportDirectory = supportDirectory
    }

    public func isGranted(_ permission: Permission) -> Bool { permissions.status(of: permission) == .granted }

    @discardableResult
    public func ensure(_ permission: Permission, for moduleName: String) -> Bool {
        if isGranted(permission) { return true }
        host.requestPermission(permission, for: moduleName)
        return false
    }

    public func supportDirectory(named name: String) -> URL {
        supportDirectory.appendingPathComponent(name, isDirectory: true)
    }

    public static func detached(preferences: PreferenceStore, supportDirectory: URL,
                                permissions: PermissionChecking = FixedPermissions()) -> ModuleContext {
        ModuleContext(host: DetachedHost(), permissions: permissions, preferences: preferences, supportDirectory: supportDirectory)
    }

    public static func sandboxed(_ name: String, granting granted: Set<Permission> = []) -> ModuleContext {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-\(name)-\(UUID().uuidString)", isDirectory: true)
        return detached(preferences: .isolated(named: "xcast.sandbox.\(name).\(UUID().uuidString)"), supportDirectory: dir,
                        permissions: FixedPermissions(granted: granted))
    }

    public var detachedHost: DetachedHost? { host as? DetachedHost }
}

@MainActor
public final class DetachedHost: XCastHosting {
    public private(set) var messages: [String] = []
    public private(set) var openedSettings: [String?] = []
    public private(set) var openedWorkspaces: [String] = []
    public private(set) var requestedPermissions: [Permission] = []
    public private(set) var menuBarStatuses: [String: MenuBarStatus] = [:]
    public private(set) var notifications: [(title: String, body: String)] = []
    public private(set) var presentedEditors: [HostedEditor] = []
    public private(set) var dismissedEditors: [HostedEditor] = []

    public init() {}
    public func openSettings(_ moduleID: String?) { openedSettings.append(moduleID) }
    public func openPermissions() { openedSettings.append(nil) }
    public func showHUD(_ message: String, symbol: String) { messages.append(message) }
    public func showLauncher() {}
    public func openWorkspace(_ moduleID: String) { openedWorkspaces.append(moduleID) }
    public func presentEditor(_ editor: HostedEditor) { presentedEditors.append(editor) }
    public func dismissEditor(_ editor: HostedEditor) { dismissedEditors.append(editor) }
    public func previousApp() -> NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
    public func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String) { menuBarStatuses[moduleID] = status }
    public func isMenuBarStatusVisible(_ moduleID: String) -> Bool { menuBarStatuses[moduleID] != nil }
    public func requestPermission(_ permission: Permission, for moduleName: String) { requestedPermissions.append(permission) }
    public func postNotification(title: String, body: String, identifier: String?) { notifications.append((title, body)) }
}

@MainActor
public final class FixedPermissions: PermissionChecking {
    public var granted: Set<Permission>
    public private(set) var requested: [Permission] = []
    public init(granted: Set<Permission> = []) { self.granted = granted }
    public func status(of permission: Permission) -> Permission.Status { granted.contains(permission) ? .granted : .notDetermined }
    public func request(_ permission: Permission) { requested.append(permission) }
}
