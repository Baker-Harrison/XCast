import AppKit
import SwiftUI
import XCastKit

struct AwakeWorkspaceView: View {
    let awake: AwakeModule
    @ObservedObject private var sessions: SessionManager
    @ObservedObject private var settingsStore: SettingsStore<AwakePreferences>
    @Environment(\.finishWorkspace) private var finish
    @State private var runningApps: [NSRunningApplication] = []
    @State private var mode = 0

    init(awake: AwakeModule) { self.awake = awake; sessions = awake.sessions; settingsStore = awake.settings }

    var body: some View {
        VStack(spacing: 14) {
            if sessions.restoreFailed {
                Button("Retry restoring sleep") { sessions.recoverClosedDisplayIfNeeded() }
            }
            Picker("Mode", selection: $mode) { Text("Duration").tag(0); Text("While App Runs").tag(1); Text("Options").tag(2) }.labelsHidden().pickerStyle(.segmented)
            if mode == 0 {
                if let c = sessions.session {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Keeping Mac awake").font(.headline)
                            Text(c.endDate.map { "Until " + AwakeFormat.time($0) } ?? c.kind.title).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if c.endDate != nil { Button("+15 min") { sessions.extend(by: 900) } }
                        Button("End") { awake.endSessionByUser() }
                    }
                }
                Spacer(minLength: 0)
                TimelineView(.everyMinute) { durationGrid(at: $0.date) }
                let opts = sessions.session?.options ?? settingsStore.value.defaultOptions
                Text(AwakeSessionOption.allowDisplaySleep.isOn(opts) ? "Display can sleep" : "Display stays on").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if mode == 1 { apps } else { optionsView }
        }
        .padding(18).onAppear { runningApps = SystemProbe.userApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in runningApps = SystemProbe.userApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in runningApps = SystemProbe.userApps() }
    }

    private var optionsView: some View {
        let activeOpts = sessions.session?.options ?? settingsStore.value.defaultOptions
        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                XCastSectionHeader("Session Options")
                ForEach([AwakeSessionOption.allowDisplaySleep, .preventClosedDisplaySleep, .moveCursor], id: \.rawValue) { opt in
                    HStack {
                        Text(opt.shortTitle).font(.system(size: 12)); Spacer()
                        Toggle("", isOn: Binding(get: { opt.isOn(activeOpts) }, set: { _ in awake.toggle(opt) })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    }
                }
            }.padding(12).xcastCard(radius: 10)
            HStack(spacing: 10) {
                XCastIconBadge(symbol: "bolt.badge.automatic.fill", color: settingsStore.value.triggersEnabled ? XCastAccent.awake : .gray, size: 26, monochrome: !settingsStore.value.triggersEnabled)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Automatic Triggers").font(.system(size: 12, weight: .semibold))
                    Text("\(settingsStore.value.triggers.count) configured").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { settingsStore.value.triggersEnabled }, set: { on in settingsStore.update { $0.triggersEnabled = on } })).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.padding(.horizontal, 12).padding(.vertical, 9).xcastCard(radius: 10)
            Spacer(minLength: 0)
        }
    }

    private func start(_ kind: SessionKind) {
        sessions.start(kind); guard let s = sessions.session else { return }; finish()
        if !settingsStore.value.notifyOnStart { awake.context.host.showHUD(s.endDate.map { "Awake until " + AwakeFormat.time($0) } ?? s.kind.title, symbol: "bolt.fill") }
    }

    private func durationGrid(at date: Date) -> some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach([15, 30, 60, 120, 240, 480], id: \.self) { m in
                    let s = Double(m) * 60
                    Button { start(.duration(s)) } label: {
                        VStack(spacing: 4) { Text(AwakeFormat.duration(s)).font(.system(size: 17, weight: .semibold)); Text(AwakeFormat.time(date.addingTimeInterval(s))).font(.caption).foregroundStyle(.secondary) }
                            .frame(maxWidth: .infinity).padding(.vertical, 10).xcastCard(radius: 11)
                    }.buttonStyle(.plain)
                }
            }
            Button("Keep awake indefinitely") { start(.indefinite) }.buttonStyle(.plain)
        }
    }

    private var apps: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(runningApps, id: \.processIdentifier) { app in
                    if let id = app.bundleIdentifier {
                        let name = app.localizedName ?? id
                        Button { start(.whileApp(bundleID: id, name: name)) } label: {
                            HStack(spacing: 9) {
                                if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                                Text(name).font(.system(size: 12.5, weight: .medium)).lineLimit(1); Spacer()
                                Text("Keep Awake").font(.system(size: 11)).foregroundStyle(.tertiary)
                            }.padding(.horizontal, 10).padding(.vertical, 6).xcastCard(radius: 7)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
