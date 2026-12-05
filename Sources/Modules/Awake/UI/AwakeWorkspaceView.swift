import AppKit
import SwiftUI
import XCastKit

struct AwakeWorkspaceView: View {
    let awake: AwakeModule
    @ObservedObject private var sessions: SessionManager
    @ObservedObject private var settingsStore: SettingsStore<AwakePreferences>
    @State private var runningApps: [NSRunningApplication] = []

    private static let tileDurations = [15, 30, 60, 120, 240, 480]
    private static let quickOptions: [AwakeSessionOption] = [.allowDisplaySleep, .preventClosedDisplaySleep, .moveCursor]

    init(awake: AwakeModule) { self.awake = awake; sessions = awake.sessions; settingsStore = awake.settings }

    var body: some View {
        HStack(spacing: 16) {
            leftColumn.frame(width: 270)
            rightColumn.frame(maxWidth: .infinity)
        }
        .padding(16)
        .onAppear { runningApps = SystemProbe.userApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in runningApps = SystemProbe.userApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in runningApps = SystemProbe.userApps() }
    }

    private var leftColumn: some View {
        let current = sessions.session, isActive = current != nil
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    XCastIconBadge(symbol: isActive ? "bolt.fill" : "bolt.slash", color: isActive ? XCastAccent.awake : .gray, size: 34, monochrome: !isActive)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isActive ? "Keeping Mac Awake" : "Sleep Allowed").font(.system(size: 14, weight: .semibold))
                        Text(current?.kind.title ?? "No active session").font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if current?.endDate != nil {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if let remaining = current?.remaining(at: ctx.date) {
                            Text(AwakeFormat.countdown(remaining)).font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(XCastAccent.awake)
                        }
                    }
                }
                Button { awake.toggleSession() } label: {
                    Text(isActive ? "End Session" : "Start Default")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(isActive ? Color.primary : Color.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isActive ? Color.primary.opacity(0.10) : XCastAccent.awake))
                }.buttonStyle(.plain)
                if current?.endDate != nil {
                    HStack(spacing: 6) {
                        ForEach(AwakeFormat.extensionPresets.prefix(3), id: \.self) { m in
                            let s = Double(m) * 60
                            Button { sessions.extend(by: s) } label: {
                                Text("+\(AwakeFormat.duration(s))").font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .frame(maxWidth: .infinity).padding(.vertical, 5).xcastCard(radius: 7)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14).xcastCard(selected: isActive, tint: isActive ? XCastAccent.awake : nil, radius: 12)

            VStack(alignment: .leading, spacing: 6) {
                XCastSectionHeader("Session Options")
                let activeOptions = current?.options ?? settingsStore.value.defaultOptions
                ForEach(Self.quickOptions, id: \.rawValue) { opt in
                    HStack {
                        Text(opt.shortTitle).font(.system(size: 12)).foregroundStyle(.primary)
                        Spacer()
                        Toggle("", isOn: Binding(get: { opt.isOn(activeOptions) }, set: { _ in awake.toggle(opt) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    }
                }
            }
            .padding(12).xcastCard(radius: 10)

            HStack(spacing: 10) {
                XCastIconBadge(symbol: "bolt.badge.automatic.fill", color: settingsStore.value.triggersEnabled ? XCastAccent.awake : .gray,
                               size: 26, monochrome: !settingsStore.value.triggersEnabled)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Automatic Triggers").font(.system(size: 12, weight: .semibold))
                    Text("\(settingsStore.value.triggers.count) configured").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { settingsStore.value.triggersEnabled }, set: { on in settingsStore.update { $0.triggersEnabled = on } }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            .padding(.horizontal, 12).padding(.vertical, 9).xcastCard(radius: 10)
            Spacer(minLength: 0)
        }
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                XCastSectionHeader("Keep Awake For")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    durationTile("Indefinite", symbol: "infinity") { sessions.start(.indefinite) }
                    ForEach(Self.tileDurations, id: \.self) { m in
                        let s = Double(m) * 60
                        durationTile(AwakeFormat.duration(s), symbol: "clock") { sessions.start(.duration(s)) }
                    }
                    durationTile("Sleep Display", symbol: "display") { DisplayControl.sleepDisplayNow() }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                XCastSectionHeader("While App Is Running", trailing: "\(runningApps.count)")
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(runningApps, id: \.processIdentifier) { app in
                            if let bundleID = app.bundleIdentifier {
                                let name = app.localizedName ?? bundleID
                                Button { sessions.start(.whileApp(bundleID: bundleID, name: name)) } label: {
                                    HStack(spacing: 9) {
                                        if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                                        Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                                        Spacer()
                                        Text("Keep Awake").font(.system(size: 11)).foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6).xcastCard(radius: 7)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func durationTile(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(XCastAccent.awake)
                Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10).xcastCard(radius: 9)
        }.buttonStyle(.plain)
    }
}
