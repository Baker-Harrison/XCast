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
                                 reasons: [("XCast", "Paste into apps, manage windows and expand snippets.", true)])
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
            } footer: {
                Text("Only permissions used by modules that are turned on are listed. This page updates by itself when you change something in System Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

    private var help: String {
        var text = "Turn on XCast in System Settings → Privacy & Security → \(permission.title)."
        if permission.needsRelaunchAfterGranting { text += " Then relaunch XCast: macOS applies it on restart." }
        if permission.canReset { text += " If it’s already on and this still says Off, the switch belongs to an older copy of XCast: click Reset, then allow it again." }
        return text
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blue.gradient)
                Image(systemName: permission.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(permission.title).font(.system(size: 13, weight: .semibold))
                ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                    (Text(reason.who).fontWeight(.medium) + Text(" – \(reason.why)\(reason.required ? "" : " (optional)")"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                if status == .denied {
                    Text(help)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                        .padding(.top, 2)
                    HStack(spacing: 8) {
                        Button("Open System Settings") { permission.openSystemSettings() }
                        if permission.canReset {
                            Button("Reset", action: onReset)
                                .help("Removes XCast from this list in System Settings and asks again")
                        }
                        if permission.needsRelaunchAfterGranting {
                            Button("Relaunch XCast") { Permission.relaunch() }
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 12)
            switch status {
            case .granted:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 12, weight: .medium))
            case .denied:
                Label("Off", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 12, weight: .medium))
            case .notDetermined:
                Button("Allow…", action: onAllow)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }
}
