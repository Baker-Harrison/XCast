import AppKit

public enum Permission: String, CaseIterable, Identifiable, Sendable {
    case accessibility, screenRecording, microphone, camera, location, calendar, notifications

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "Screen Recording"
        case .microphone: return "Microphone"
        case .camera: return "Camera"
        case .location: return "Location"
        case .calendar: return "Calendars"
        case .notifications: return "Notifications"
        }
    }

    public var symbol: String {
        switch self {
        case .accessibility: return "accessibility"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .microphone: return "mic.fill"
        case .camera: return "camera.fill"
        case .location: return "location.fill"
        case .calendar: return "calendar"
        case .notifications: return "bell.badge.fill"
        }
    }

    public enum Status: Sendable { case granted, denied, notDetermined }

    public var needsRelaunchAfterGranting: Bool { self == .screenRecording }

    var privacyService: String? {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "ScreenCapture"
        case .microphone: return "Microphone"
        case .camera: return "Camera"
        case .calendar: return "Calendar"
        case .location, .notifications: return nil
        }
    }

    public var canReset: Bool { privacyService != nil }

    var systemSettingsURL: URL? {
        switch self {
        case .accessibility: return Self.privacyPane("Privacy_Accessibility")
        case .screenRecording: return Self.privacyPane("Privacy_ScreenCapture")
        case .microphone: return Self.privacyPane("Privacy_Microphone")
        case .camera: return Self.privacyPane("Privacy_Camera")
        case .location: return Self.privacyPane("Privacy_LocationServices")
        case .calendar: return Self.privacyPane("Privacy_Calendars")
        case .notifications: return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        }
    }

    private static func privacyPane(_ anchor: String) -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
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
