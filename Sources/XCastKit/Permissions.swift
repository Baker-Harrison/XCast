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
            return AXIsProcessTrusted() ? .granted : (asked ? .denied : .notDetermined)
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? .granted : (asked ? .denied : .notDetermined)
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

    /// Accessibility and Screen Recording have no "denied" state macOS will report: once the
    /// system prompt has been shown, all we can do is send people to System Settings.
    /// XCast remembers that it asked, so it shows one prompt and then clear instructions.
    private var askedKey: String { "permissions.asked.\(rawValue)" }
    private var asked: Bool {
        get { UserDefaults.standard.bool(forKey: askedKey) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: askedKey) }
    }

    /// Screen Recording only takes effect after XCast restarts.
    public var needsRelaunchAfterGranting: Bool { self == .screenRecording }

    /// The system's prompt the first time, then System Settings at the right pane.
    /// Never both at once.
    @MainActor
    public func request() {
        switch self {
        case .accessibility:
            if AXIsProcessTrusted() { return }
            if asked { openSystemSettings(); return }
            asked = true
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .screenRecording:
            if CGPreflightScreenCaptureAccess() { return }
            if asked { openSystemSettings(); return }
            asked = true
            _ = CGRequestScreenCaptureAccess()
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

    /// The `tccutil` service name, for permissions macOS lets an app reset.
    private var tccService: String? {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "ScreenCapture"
        case .microphone: return "Microphone"
        case .camera: return "Camera"
        case .calendar: return "Calendar"
        case .location, .notifications: return nil
        }
    }

    public var canReset: Bool { tccService != nil }

    /// Clears XCast's entry in System Settings and asks again. Fixes the case where the switch
    /// shows XCast as allowed but the grant belongs to an older build (macOS ties it to the
    /// app's code signature), so macOS still treats XCast as not allowed.
    @MainActor
    public func reset() {
        guard let service = tccService, let id = Bundle.main.bundleIdentifier else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", service, id]
        try? task.run()
        task.waitUntilExit()
        asked = false
        request()
    }

    /// Quits XCast and opens it again, so macOS applies a newly granted permission.
    @MainActor
    public static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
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
