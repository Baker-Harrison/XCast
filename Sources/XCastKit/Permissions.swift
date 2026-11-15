import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import UserNotifications

/// A macOS privacy permission. Shown on XCast's single Permissions page,
/// together with every module that needs it and why.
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

    public enum Status { case granted, denied, notDetermined }

    @MainActor
    public var status: Status {
        switch self {
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .notDetermined
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
        case .microphone:
            return Self.avStatus(.audio)
        case .camera:
            return Self.avStatus(.video)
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
        case .notifications:
            return NotificationStatus.shared.status
        }
    }

    private static func avStatus(_ type: AVMediaType) -> Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notDetermined
        }
    }

    /// Shows the system prompt where macOS has one, otherwise opens System Settings at the right pane.
    @MainActor
    public func request() {
        switch self {
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { openSystemSettings() }
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() { openSystemSettings() }
        case .microphone, .camera:
            let type: AVMediaType = self == .microphone ? .audio : .video
            if AVCaptureDevice.authorizationStatus(for: type) == .notDetermined {
                AVCaptureDevice.requestAccess(for: type) { _ in }
            } else {
                openSystemSettings()
            }
        case .location:
            if status == .notDetermined { LocationRequester.shared.request() } else { openSystemSettings() }
        case .calendar:
            if status == .notDetermined {
                EKEventStore().requestFullAccessToEvents { _, _ in }
            } else {
                openSystemSettings()
            }
        case .notifications:
            if status == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                    Task { @MainActor in NotificationStatus.shared.refresh() }
                }
            } else {
                openSystemSettings()
            }
        }
    }

    public func openSystemSettings() {
        let anchor: String
        switch self {
        case .accessibility: anchor = "Privacy_Accessibility"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        case .microphone: anchor = "Privacy_Microphone"
        case .camera: anchor = "Privacy_Camera"
        case .location: anchor = "Privacy_LocationServices"
        case .calendar: anchor = "Privacy_Calendars"
        case .notifications:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Why a module needs a permission.
public struct ModulePermission: Sendable {
    public var permission: Permission
    public var reason: String
    /// False when the module works without it and only loses a feature.
    public var required: Bool

    public init(_ permission: Permission, reason: String, required: Bool = true) {
        self.permission = permission
        self.reason = reason
        self.required = required
    }
}

/// Notification authorization can only be read asynchronously; this keeps the last answer.
@MainActor
final class NotificationStatus {
    static let shared = NotificationStatus()
    private(set) var status: Permission.Status = .notDetermined

    init() { refresh() }

    func refresh() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let value: Permission.Status
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: value = .granted
            case .denied: value = .denied
            default: value = .notDetermined
            }
            Task { @MainActor in NotificationStatus.shared.status = value }
        }
    }
}

@MainActor
final class LocationRequester: NSObject, CLLocationManagerDelegate {
    static let shared = LocationRequester()
    private let manager = CLLocationManager()
    override init() { super.init(); manager.delegate = self }
    func request() { manager.requestWhenInUseAuthorization() }
}
