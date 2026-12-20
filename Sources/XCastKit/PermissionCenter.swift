import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import UserNotifications

public enum Permission: String, CaseIterable, Identifiable, Sendable {
    case accessibility, screenRecording, microphone, camera, location, calendar, notifications
    public enum Status: Sendable { case granted, denied, notDetermined }

    public var id: String { rawValue }
    public var title: String { meta.title }
    public var symbol: String { meta.symbol }
    var privacyService: String? { meta.service }
    public var canReset: Bool { privacyService != nil }
    public var needsRelaunchAfterGranting: Bool { self == .screenRecording }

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
        if let url = URL(string: meta.url) { NSWorkspace.shared.open(url) }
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
        self.permission = permission; self.reason = reason; self.required = required
    }
}

@MainActor
public protocol PermissionChecking: AnyObject {
    func status(of permission: Permission) -> Permission.Status
    func request(_ permission: Permission)
}

@MainActor
public final class PermissionCenter: NSObject, PermissionChecking, CLLocationManagerDelegate {
    private let preferences: PreferenceStore
    private var notificationStatus: Permission.Status = .notDetermined
    private var locationManager: CLLocationManager?

    public init(preferences: PreferenceStore) {
        self.preferences = preferences
        super.init()
        refreshNotificationStatus()
    }

    public func status(of permission: Permission) -> Permission.Status {
        switch permission {
        case .accessibility: return AXIsProcessTrusted() ? .granted : (asked(permission) ? .denied : .notDetermined)
        case .screenRecording: return CGPreflightScreenCaptureAccess() ? .granted : (asked(permission) ? .denied : .notDetermined)
        case .microphone: return Self.captureStatus(.audio)
        case .camera: return Self.captureStatus(.video)
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .authorizedAlways, .authorized: return .granted
            case .denied, .restricted: return .denied
            default: return .notDetermined
            }
        case .calendar:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess, .authorized: return .granted
            case .denied, .restricted, .writeOnly: return .denied
            default: return .notDetermined
            }
        case .notifications: return notificationStatus
        }
    }

    public func request(_ permission: Permission) {
        switch permission {
        case .accessibility:
            promptOrOpen(permission, granted: AXIsProcessTrusted()) { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        case .screenRecording:
            promptOrOpen(permission, granted: CGPreflightScreenCaptureAccess()) { _ = CGRequestScreenCaptureAccess() }
        case .microphone, .camera:
            let type: AVMediaType = permission == .microphone ? .audio : .video
            if AVCaptureDevice.authorizationStatus(for: type) == .notDetermined { AVCaptureDevice.requestAccess(for: type) { _ in } }
            else { permission.openSystemSettings() }
        case .location, .calendar, .notifications:
            guard status(of: permission) == .notDetermined else { permission.openSystemSettings(); return }
            if permission == .location {
                let manager = locationManager ?? CLLocationManager()
                manager.delegate = self; locationManager = manager
                manager.requestWhenInUseAuthorization()
            } else if permission == .calendar {
                EKEventStore().requestFullAccessToEvents { _, _ in }
            } else {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
                    Task { @MainActor in self?.refreshNotificationStatus() }
                }
            }
        }
    }

    private func promptOrOpen(_ permission: Permission, granted: Bool, prompt: () -> Void) {
        if granted { return }
        if asked(permission) { permission.openSystemSettings(); return }
        markAsked(permission, true); prompt()
    }

    public func reset(_ permission: Permission) {
        guard let service = permission.privacyService, let id = Bundle.main.bundleIdentifier else { return }
        Task {
            await Task.detached(priority: .userInitiated) {
                _ = try? Subprocess.capture("/usr/bin/tccutil", arguments: ["reset", service, id], timeout: 5)
            }.value
            markAsked(permission, false); request(permission)
        }
    }

    public func refreshNotificationStatus() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let value: Permission.Status = switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: .granted
            case .denied: .denied
            default: .notDetermined
            }
            Task { @MainActor in self?.notificationStatus = value }
        }
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {}
    private func asked(_ p: Permission) -> Bool { preferences.bool(forKey: "permissions.asked.\(p.rawValue)") }
    private func markAsked(_ p: Permission, _ v: Bool) { preferences.set(v, forKey: "permissions.asked.\(p.rawValue)") }

    private static func captureStatus(_ type: AVMediaType) -> Permission.Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }
}
