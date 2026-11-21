import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import UserNotifications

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
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : (asked(permission) ? .denied : .notDetermined)
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? .granted : (asked(permission) ? .denied : .notDetermined)
        case .microphone:
            return Self.captureStatus(.audio)
        case .camera:
            return Self.captureStatus(.video)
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
            return notificationStatus
        }
    }

    public func request(_ permission: Permission) {
        switch permission {
        case .accessibility:
            if AXIsProcessTrusted() { return }
            if asked(permission) { permission.openSystemSettings(); return }
            markAsked(permission, true)
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .screenRecording:
            if CGPreflightScreenCaptureAccess() { return }
            if asked(permission) { permission.openSystemSettings(); return }
            markAsked(permission, true)
            _ = CGRequestScreenCaptureAccess()
        case .microphone, .camera:
            let type: AVMediaType = permission == .microphone ? .audio : .video
            if AVCaptureDevice.authorizationStatus(for: type) == .notDetermined {
                AVCaptureDevice.requestAccess(for: type) { _ in }
            } else {
                permission.openSystemSettings()
            }
        case .location:
            guard status(of: permission) == .notDetermined else { permission.openSystemSettings(); return }
            let manager = locationManager ?? CLLocationManager()
            manager.delegate = self
            locationManager = manager
            manager.requestWhenInUseAuthorization()
        case .calendar:
            guard status(of: permission) == .notDetermined else { permission.openSystemSettings(); return }
            EKEventStore().requestFullAccessToEvents { _, _ in }
        case .notifications:
            guard status(of: permission) == .notDetermined else { permission.openSystemSettings(); return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
                Task { @MainActor in self?.refreshNotificationStatus() }
            }
        }
    }

    public func reset(_ permission: Permission) {
        guard let service = permission.privacyService, let id = Bundle.main.bundleIdentifier else { return }
        Task {
            await Task.detached(priority: .userInitiated) {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                task.arguments = ["reset", service, id]
                try? task.run()
                task.waitUntilExit()
            }.value
            markAsked(permission, false)
            request(permission)
        }
    }

    public func refreshNotificationStatus() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let value: Permission.Status
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: value = .granted
            case .denied: value = .denied
            default: value = .notDetermined
            }
            Task { @MainActor in self?.notificationStatus = value }
        }
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {}

    private func askedKey(_ permission: Permission) -> String { "permissions.asked.\(permission.rawValue)" }
    private func asked(_ permission: Permission) -> Bool { preferences.bool(forKey: askedKey(permission)) }
    private func markAsked(_ permission: Permission, _ value: Bool) { preferences.set(value, forKey: askedKey(permission)) }

    private static func captureStatus(_ type: AVMediaType) -> Permission.Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notDetermined
        }
    }
}
