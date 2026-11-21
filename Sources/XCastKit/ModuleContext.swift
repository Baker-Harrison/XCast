import Foundation

@MainActor
public struct ModuleContext {
    public let host: XCastHosting
    public let permissions: PermissionChecking
    public let preferences: PreferenceStore
    public let supportDirectory: URL

    public init(host: XCastHosting, permissions: PermissionChecking, preferences: PreferenceStore, supportDirectory: URL) {
        self.host = host
        self.permissions = permissions
        self.preferences = preferences
        self.supportDirectory = supportDirectory
    }

    public func isGranted(_ permission: Permission) -> Bool {
        permissions.status(of: permission) == .granted
    }

    @discardableResult
    public func ensure(_ permission: Permission, for moduleName: String) -> Bool {
        if isGranted(permission) { return true }
        host.requestPermission(permission, for: moduleName)
        return false
    }

    public func supportDirectory(named name: String) -> URL {
        supportDirectory.appendingPathComponent(name, isDirectory: true)
    }
}
