import AppKit
import SwiftUI
import XCastKit

struct AwakeWorkspaceView: View {
    let awake: AwakeModule
    @ObservedObject private var sessions: SessionManager
    @ObservedObject private var settingsStore: SettingsStore<AwakePreferences>
    @State private var runningApps: [NSRunningApplication] = []
    @State private var tick = 0

    init(awake: AwakeModule) {
        self.awake = awake
        self.sessions = awake.sessions
        self.settingsStore = awake.settings
    }

    var body: some View {
        let _ = tick
        HStack(spacing: 16) {
            leftColumn
                .frame(width: 270)
            rightColumn
                .frame(maxWidth: .infinity)
        }
        .padding(16)
        .onAppear { runningApps = SystemProbe.userApps() }
    }

    private var leftColumn: some View {
        let current = sessions.session
        let isActive = current != nil
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    XCastIconBadge(symbol: isActive ? "bolt.fill" : "bolt.slash", color: isActive ? XCastAccent.awake : .gray, size: 34, monochrome: !isActive)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isActive ? "Keeping Mac Awake" : "Sleep Allowed")
                            .font(.system(size: 14, weight: .semibold))
                        Text(current?.kind.title ?? "No active session")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let remaining = current?.remaining {
                    Text(AwakeFormat.countdown(remaining))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(XCastAccent.awake)
                }

                HStack(spacing: 8) {
                    Button {
                        awake.toggleSession()
                        tick &+= 1
                    } label: {
                        Text(isActive ? "End Session" : "Start Default")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isActive ? Color.primary : Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isActive ? Color.primary.opacity(0.10) : XCastAccent.awake)
                            )
                    }
                    .buttonStyle(.plain)
                }

                if current?.endDate != nil {
                    HStack(spacing: 6) {
                        extendButton("+15m", seconds: 900)
                        extendButton("+30m", seconds: 1800)
                        extendButton("+1h", seconds: 3600)
                    }
                }
            }
            .padding(14)
            .xcastCard(selected: isActive, tint: isActive ? XCastAccent.awake : nil, radius: 12)

            VStack(alignment: .leading, spacing: 6) {
                XCastSectionHeader("Session Options")
                optionToggle("Allow Display Sleep", option: .allowDisplaySleep)
                optionToggle("Prevent Closed-Display Sleep", option: .preventClosedDisplaySleep)
                optionToggle("Move Cursor When Idle", option: .moveCursor)
            }
            .padding(12)
            .xcastCard(radius: 10)

            HStack(spacing: 10) {
                XCastIconBadge(symbol: "bolt.badge.automatic.fill",
                               color: settingsStore.value.triggersEnabled ? XCastAccent.awake : .gray,
                               size: 26,
                               monochrome: !settingsStore.value.triggersEnabled)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Automatic Triggers")
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(settingsStore.value.triggers.count) configured")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { settingsStore.value.triggersEnabled },
                    set: { enabled in settingsStore.update { $0.triggersEnabled = enabled } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .xcastCard(radius: 10)

            Spacer(minLength: 0)
        }
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                XCastSectionHeader("Keep Awake For")
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
                LazyVGrid(columns: columns, spacing: 8) {
                    durationTile("Indefinite", symbol: "infinity") {
                        sessions.start(.indefinite)
                    }
                    durationTile("15 min", symbol: "clock") { sessions.start(.duration(15 * 60)) }
                    durationTile("30 min", symbol: "clock") { sessions.start(.duration(30 * 60)) }
                    durationTile("1 hour", symbol: "clock") { sessions.start(.duration(60 * 60)) }
                    durationTile("2 hours", symbol: "clock") { sessions.start(.duration(120 * 60)) }
                    durationTile("4 hours", symbol: "clock") { sessions.start(.duration(240 * 60)) }
                    durationTile("8 hours", symbol: "clock") { sessions.start(.duration(480 * 60)) }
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
                                Button {
                                    sessions.start(.whileApp(bundleID: bundleID, name: name))
                                } label: {
                                    HStack(spacing: 9) {
                                        if let icon = app.icon {
                                            Image(nsImage: icon)
                                                .resizable()
                                                .frame(width: 18, height: 18)
                                        }
                                        Text(name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("Keep Awake")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .xcastCard(radius: 7)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func extendButton(_ label: String, seconds: TimeInterval) -> some View {
        Button {
            sessions.extend(by: seconds)
            tick &+= 1
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .xcastCard(radius: 7)
        }
        .buttonStyle(.plain)
    }

    private func optionToggle(_ title: String, option: AwakeSessionOption) -> some View {
        let activeOptions = sessions.session?.options ?? settingsStore.value.defaultOptions
        return HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
            Spacer()
            Toggle("", isOn: Binding(
                get: { option.isOn(activeOptions) },
                set: { _ in awake.toggle(option) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
    }

    private func durationTile(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            tick &+= 1
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(XCastAccent.awake)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .xcastCard(radius: 9)
        }
        .buttonStyle(.plain)
    }
}
