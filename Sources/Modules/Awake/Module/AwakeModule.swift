import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class AwakeModule: XCastModule {
    public let id = "awake", name = "Keep Awake", symbol = "bolt.fill", color = Color.orange
    public let summary = "Keeps your Mac awake for a while, while an app runs or a file downloads, or when triggers match."
    static let hotKeyCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(cmdKey | optionKey | controlKey))
    private static let keywords = ["awake", "caffeinate", "amphetamine", "sleep", "insomnia", "coffee"]

    let context: ModuleContext, system: AwakeSystem, settings: SettingsStore<AwakePreferences>, sessions: SessionManager, triggers: TriggerEngine
    private(set) var isStarted = false, hotKey: HotKey?
    private var statusMenu: AwakeStatusMenu?, settingsChanges: AnyCancellable?, sleepObserver: NSObjectProtocol?

    public convenience init(context: ModuleContext) { self.init(context: context, system: .live(preferences: context.preferences)) }

    init(context: ModuleContext, system: AwakeSystem, now: @escaping () -> Date = Date.init) {
        self.context = context; self.system = system
        settings = SettingsStore(key: "awake.prefs.v1", defaults: AwakePreferences(), preferences: context.preferences,
                                 migrations: [.legacyDomain("com.xamphetamine.app", key: "prefs.v1")])
        sessions = SessionManager(settings: settings, host: context.host, system: system, now: now)
        triggers = TriggerEngine(settings: settings, sessions: sessions, readings: system.readings, probeAsync: system.probeAsync)
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true; sessions.recoverClosedDisplayIfNeeded()
        statusMenu = AwakeStatusMenu(awake: self)
        sessions.onChange = { [weak self] in self?.refreshMenuBarStatus() }
        settingsChanges = settings.$value.sink { [weak self] prefs in
            MainThread.next {
                guard let self else { return }
                self.sessions.rescheduleTimer(); self.refreshMenuBarStatus(); self.setHotKeyEnabled(prefs.hotkeyEnabled)
            }
        }
        triggers.followSettings()
        sleepObserver = MainThread.observe(NSWorkspace.willSleepNotification, in: NSWorkspace.shared.notificationCenter) { [weak self] in self?.systemWillSleep() }
        if settings.value.startSessionAtLaunch && !sessions.isActive { sessions.startDefault() }
        refreshMenuBarStatus()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false; sessions.end(reason: nil, notify: false); triggers.stopFollowingSettings()
        settingsChanges = nil; hotKey = nil; sessions.onChange = nil; statusMenu = nil
        if let obs = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs); sleepObserver = nil }
        context.host.setMenuBarStatus(nil, for: id)
    }

    func systemWillSleep() { if settings.value.endSessionOnSleep { sessions.end(reason: "Your Mac went to sleep.") } }
    var menuBarStatus: MenuBarStatus? {
        sessions.session.map { MenuBarStatus(symbol: settings.value.iconStyle.activeSymbol, text: settings.value.showRemainingTime ? $0.remaining.map(AwakeFormat.countdown) : nil, importance: .activity) }
    }
    func refreshMenuBarStatus() { context.host.setMenuBarStatus(menuBarStatus, for: id) }
    func toggleSession() { if sessions.isActive { endSessionByUser() } else { sessions.startDefault() } }
    func startFromPrompt(_ prompt: () -> SessionKind?) { if let kind = prompt() { sessions.start(kind) } }
    func endSessionByUser() { guard let c = sessions.session else { return }; triggers.userEnded(c); sessions.end(reason: "You ended the session.", notify: false) }
    func toggle(_ opt: AwakeSessionOption) {
        if let c = sessions.session { sessions.updateOptions(opt.toggled(c.options)) } else { settings.update { $0.defaultOptions = opt.toggled($0.defaultOptions) } }
    }

    private func setHotKeyEnabled(_ enabled: Bool) {
        guard isStarted else { return }
        if enabled, hotKey == nil {
            hotKey = HotKey(combo: Self.hotKeyCombo) { [weak self] in self?.toggleSession() }
            if hotKey == nil { NSLog("XCast Keep Awake: could not register \(Self.hotKeyCombo.displayString)") }
        } else if !enabled { hotKey = nil }
    }

    public func livePills() -> [ModuleLivePill] {
        guard let c = sessions.session else { return [] }
        return [ModuleLivePill(
            id: "awake-active", moduleID: id, title: c.remaining.map(AwakeFormat.countdown) ?? "Awake", subtitle: c.kind.title,
            symbol: "bolt.fill", tint: XCastAccent.awake, priority: 60,
            openAction: { [weak self] in if let self { self.context.host.openWorkspace(self.id) } },
            quickAction: { [weak self] in self?.endSessionByUser(); return "Your Mac can sleep again" },
            quickActionSymbol: "xmark", quickActionHelp: "End Keep Awake Session")]
    }

    public func workspace() -> ModuleWorkspace? {
        ModuleWorkspace(id: id, title: "Keep Awake", symbol: symbol, tint: XCastAccent.awake,
                        subtitle: "Prevent sleep for a duration, while an app runs, or via triggers",
                        makeView: { [self] in AnyView(AwakeWorkspaceView(awake: self)) })
    }
    public func menuItems() -> [NSMenuItem] { statusMenu.map { [submenu(delegate: $0, icon: settings.value.iconStyle.activeSymbol)] } ?? [] }
    public func settingsView() -> AnyView? { AnyView(AwakeSettingsView(awake: self)) }
    public var permissions: [ModulePermission] {
        [ModulePermission(.notifications, reason: "Tell you when a session starts, is about to end, or ends.", required: false),
         ModulePermission(.location, reason: "Read the Wi-Fi network name for Wi-Fi triggers.", required: false)]
    }

    public func commands() -> [ModuleCommand] {
        let kw = Self.keywords, prefs = settings.value
        var list: [ModuleCommand] = []
        if let c = sessions.session {
            let sub = c.kind.title + (c.remaining.map { " · \(AwakeFormat.duration($0)) left" } ?? "")
            list.append(command("toggle", "End Keep Awake Session", subtitle: sub, symbol: "bolt.slash.fill", keywords: kw + ["stop", "end"]) { [weak self] in
                self?.endSessionByUser(); return "Your Mac can sleep again"
            }.accessory("Active"))
            if c.endDate != nil {
                list.append(ModuleCommand(id: "extend", title: "Extend Keep Awake Session", subtitle: sub, icon: .symbol("plus.circle.fill", color),
                                          keywords: kw + ["more", "longer"], action: .list(title: "Extend Session", placeholder: "Extend by…") { [weak self] in self?.extensionCommands() ?? [] }))
            }
        } else {
            list.append(command("toggle", "Keep Mac Awake", subtitle: prefs.defaultSessionKind.title, symbol: "bolt.fill", keywords: kw + ["start"]) { [weak self] in
                self?.sessions.startDefault(); return "Keeping your Mac awake"
            })
        }
        return list + [
            ModuleCommand(id: "for", title: "Keep Mac Awake For…", subtitle: "Pick a duration or a time", icon: .symbol("timer", color),
                          keywords: kw + ["duration", "until", "timer"], action: .list(title: "Keep Awake For", placeholder: "Search durations…") { [weak self] in self?.durationCommands() ?? [] }),
            ModuleCommand(id: "while-app", title: "Keep Mac Awake While App Is Running", icon: .symbol("app.badge.checkmark", color), keywords: kw,
                          action: .list(title: "While App Is Running", placeholder: "Search running apps…") { [weak self] in self?.runningAppCommands() ?? [] }),
            command("while-download", "Keep Mac Awake Until Download Finishes", symbol: "arrow.down.circle.fill", keywords: kw + ["download", "file"]) { [weak self] in self?.startFromPrompt(AwakeSessionPrompts.whileDownloading); return nil },
            command("sleep-display", "Sleep Display Now", subtitle: "Keep Awake", symbol: "display", keywords: ["screen", "monitor", "off"]) { SystemProbe.sleepDisplayNow(); return nil },
            command("triggers", prefs.triggersEnabled ? "Turn Off Keep Awake Triggers" : "Turn On Keep Awake Triggers",
                    subtitle: "\(prefs.triggers.count) trigger\(prefs.triggers.count == 1 ? "" : "s")", symbol: "bolt.badge.automatic.fill", keywords: kw + ["automatic", "trigger"]) { [weak self] in
                guard let self else { return nil }; self.settings.update { $0.triggersEnabled.toggle() }
                return self.settings.value.triggersEnabled ? "Triggers on" : "Triggers off"
            },
            command("settings", "Keep Awake Settings", symbol: "gearshape.fill", keywords: kw + ["preferences", "options"]) { [weak self] in if let self { self.context.host.openSettings(self.id) }; return nil },
        ]
    }

    public func results(for query: String) -> [ModuleCommand] {
        guard let s = AwakeDurationQuery.seconds(in: query) else { return [] }
        let label = AwakeFormat.duration(s)
        return [command("quick", "Keep Mac Awake for \(label)", subtitle: "Ends at \(AwakeFormat.dateTime(Date().addingTimeInterval(s)))", symbol: "bolt.fill") { [weak self] in
            self?.sessions.start(.duration(s)); return "Keeping your Mac awake for \(label)"
        }]
    }

    func extensionCommands() -> [ModuleCommand] {
        AwakeFormat.extensionPresets.map { m in
            let s = Double(m) * 60
            return command("extend-\(m)", "Extend by \(AwakeFormat.duration(s))", symbol: "plus.circle") { [weak self] in self?.sessions.extend(by: s); return "Extended by \(AwakeFormat.duration(s))" }
        }
    }

    func durationCommands() -> [ModuleCommand] {
        [command("indefinitely", "Indefinitely", symbol: "infinity") { [weak self] in self?.sessions.start(.indefinite); return "Keeping your Mac awake" }]
        + AwakeFormat.durationPresets.map { m in
            let s = Double(m) * 60
            return command("for-\(m)", AwakeFormat.duration(s), subtitle: "Until \(AwakeFormat.dateTime(Date().addingTimeInterval(s)))", symbol: "clock") { [weak self] in
                self?.sessions.start(.duration(s)); return "Keeping your Mac awake for \(AwakeFormat.duration(s))"
            }
        } + [
            command("custom", "Custom Duration…", symbol: "slider.horizontal.3") { [weak self] in self?.startFromPrompt(AwakeSessionPrompts.customDuration); return nil },
            command("until", "Until a Specific Time…", symbol: "calendar.badge.clock") { [weak self] in self?.startFromPrompt(AwakeSessionPrompts.untilTime); return nil },
        ]
    }

    private func runningAppCommands() -> [ModuleCommand] {
        SystemProbe.userApps().compactMap { app in
            guard let id = app.bundleIdentifier else { return nil }
            let name = app.localizedName ?? id
            return ModuleCommand(id: "app-\(id)", title: name, subtitle: "Keep awake while it runs", icon: .fileIcon(app.bundleURL?.path, fallback: "app", color),
                                 action: .run { [weak self] in self?.sessions.start(.whileApp(bundleID: id, name: name)); return "Keeping your Mac awake while \(name) runs" })
        }
    }
}
