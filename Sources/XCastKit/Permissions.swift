import AppKit

public enum Permission: String, CaseIterable, Identifiable, Sendable {
    case accessibility, screenRecording, microphone, camera, location, calendar, notifications

    public var id: String { rawValue }

    public var title: String { meta.title }
    public var symbol: String { meta.symbol }
    var privacyService: String? { meta.service }
    public var canReset: Bool { privacyService != nil }
    public var needsRelaunchAfterGranting: Bool { self == .screenRecording }

    public enum Status: Sendable { case granted, denied, notDetermined }

    var systemSettingsURL: URL? { URL(string: meta.url) }

    private var meta: (title: String, symbol: String, service: String?, url: String) {
        let p = "x-apple.systempreferences:com.apple.preference.security?"
        switch self {
        case .accessibility: return ("Accessibility", "accessibility", "Accessibility", p + "Privacy_Accessibility")
        case .screenRecording: return ("Screen Recording", "rectangle.dashed.badge.record", "ScreenCapture", p + "Privacy_ScreenCapture")
        case .microphone: return ("Microphone", "mic.fill", "Microphone", p + "Privacy_Microphone")
        case .camera: return ("Camera", "camera.fill", "Camera", p + "Privacy_Camera")
        case .location: return ("Location", "location.fill", nil, p + "Privacy_LocationServices")
        case .calendar: return ("Calendars", "calendar", "Calendar", p + "Privacy_Calendars")
        case .notifications: return ("Notifications", "bell.badge.fill", nil, "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        }
    }

    public func openSystemSettings() {
        if let url = systemSettingsURL { NSWorkspace.shared.open(url) }
    }

    @MainActor
    public static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

public struct ModulePermission: Sendable {
    public var permission: Permission
    public var reason: String
    public var required: Bool

    public init(_ permission: Permission, reason: String, required: Bool = true) {
        self.permission = permission
        self.reason = reason
        self.required = required
    }
}
