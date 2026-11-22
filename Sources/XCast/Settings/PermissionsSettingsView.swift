import AppKit
import SwiftUI
import XCastKit

struct PermissionsSettingsView: View {
    @ObservedObject var registry: ModuleRegistry
    let permissions: PermissionCenter
    @State private var statuses: [Permission: Permission.Status] = [:]

    private struct Need: Identifiable {
        let permission: Permission
        var reasons: [(who: String, why: String, required: Bool)]
        var id: String { permission.rawValue }
    }

    private var needs: [Need] {
        var byPermission: [Permission: Need] = [
            .accessibility: Need(permission: .accessibility,
                                 reasons: [("XCast", "Paste, window management, and snippets", true)])
        ]
        for module in registry.active {
            for p in module.permissions {
                byPermission[p.permission, default: Need(permission: p.permission, reasons: [])]
                    .reasons.append((module.name, p.reason, p.required))
            }
        }
        return Permission.allCases.compactMap { byPermission[$0] }
    }

    var body: some View {
        Form {
            Section {
                ForEach(needs) { need in
                    PermissionRow(
                        permission: need.permission,
                        reasons: need.reasons,
                        status: statuses[need.permission] ?? permissions.status(of: need.permission),
                        onAllow: {
                            permissions.request(need.permission)
                            refreshSoon()
                        },
                        onReset: {
                            permissions.reset(need.permission)
                            refreshSoon()
                        }
                    )
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { refresh() }
            }
        }
    }

    private func refresh() {
        permissions.refreshNotificationStatus()
        var updated: [Permission: Permission.Status] = [:]
        for permission in Permission.allCases {
            updated[permission] = permissions.status(of: permission)
        }
        statuses = updated
    }

    private func refreshSoon() {
        MainThread.after(0.6) { refresh() }
    }
}

private struct PermissionRow: View {
    let permission: Permission
    let reasons: [(who: String, why: String, required: Bool)]
    let status: Permission.Status
    let onAllow: () -> Void
    let onReset: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            XCastIconBadge(symbol: permission.symbol, color: .blue, size: 26)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(permission.title)
                    .font(.system(size: 13, weight: .semibold))
                ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                    (Text(reason.who).fontWeight(.medium) + Text(" · \(reason.why)"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                if status == .denied {
                    HStack(spacing: 6) {
                        Button("Open Settings") { permission.openSystemSettings() }
                        if permission.canReset {
                            Button("Reset", action: onReset)
                        }
                        if permission.needsRelaunchAfterGranting {
                            Button("Relaunch") { Permission.relaunch() }
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 12)
            switch status {
            case .granted:
                Text("Allowed")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.green.opacity(0.14)))
            case .denied:
                Text("Off")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
            case .notDetermined:
                Button("Allow", action: onAllow)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }
}
