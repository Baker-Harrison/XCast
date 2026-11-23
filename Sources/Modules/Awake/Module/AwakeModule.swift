import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class AwakeModule: XCastModule {
    public let id = "awake"
    public let name = "Keep Awake"
    public let summary = "Keeps your Mac awake for a while, while an app runs or a file downloads, or when triggers match."
    public let symbol = "bolt.fill"
    public let color = Color.orange

    static let hotKeyCombo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(cmdKey | optionKey | controlKey))

    let context: ModuleContext
    let system: AwakeSystem
    let settings: SettingsStore<AwakePreferences>
    let sessions: SessionManager
    let triggers: TriggerEngine
    private(set) var isStarted = false
    private var statusMenu: AwakeStatusMenu?
    private(set) var hotKey: HotKey?
    private var settingsChanges: AnyCancellable?
    private var sleepObserver: NSObjectProtocol?

    public convenience init(context: ModuleContext) {
        self.init(context: context, system: .live(preferences: context.preferences))
    }

    init(context: ModuleContext, system: AwakeSystem, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.system = system
        settings = SettingsStore(key: "awake.prefs.v1", defaults: AwakePreferences(), preferences: context.preferences,
                                 migrations: [.legacyDomain("com.xamphetamine.app", key: "prefs.v1")])
        sessions = SessionManager(settings: settings, host: context.host, system: system, now: now)
        triggers = TriggerEngine(settings: settings, sessions: sessions, readings: system.readings)
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        sessions.recoverClosedDisplayIfNeeded()
        statusMenu = AwakeStatusMenu(awake: self)
        sessions.onChange = { [weak self] in self?.refreshMenuBarStatus() }
        settingsChanges = settings.$value.sink { [weak self] prefs in
            MainThread.next {
                self?.refreshMenuBarStatus()
                self?.setHotKeyEnabled(prefs.hotkeyEnabled)
            }
        }
        triggers.followSettings()
        sleepObserver = MainThread.observe(NSWorkspace.willSleepNotification, in: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.systemWillSleep()
        }
        if settings.value.startSessionAtLaunch && !sessions.isActive { sessions.startDefault() }
        refreshMenuBarStatus()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false
        sessions.end(reason: nil, notify: false)
        triggers.stopFollowingSettings()
        settingsChanges = nil
        hotKey = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        sessions.onChange = nil
        statusMenu = nil
        context.host.setMenuBarStatus(nil, for: id)
    }

    func systemWillSleep() {
        if settings.value.endSessionOnSleep { sessions.end(reason: "Your Mac went to sleep.") }
    }

    var menuBarStatus: MenuBarStatus? {
        guard let current = sessions.session else { return nil }
        let prefs = settings.value
        let text = prefs.showRemainingTime ? current.remaining.map(AwakeFormat.countdown) : nil
        return MenuBarStatus(symbol: prefs.iconStyle.activeSymbol, text: text, importance: .activity)
    }

    func refreshMenuBarStatus() {
        context.host.setMenuBarStatus(menuBarStatus, for: id)
    }

    func toggleSession() {
        if sessions.isActive { endSessionByUser() } else { sessions.startDefault() }
    }

    func endSessionByUser() {
        guard let current = sessions.session else { return }
        triggers.userEnded(current)
        sessions.end(reason: "You ended the session.", notify: false)
    }

    func startFromPrompt(_ prompt: () -> SessionKind?) {
        if let kind = prompt() { sessions.start(kind) }
    }

    func toggle(_ option: AwakeSessionOption) {
        if let current = sessions.session {
            sessions.updateOptions(option.toggled(current.options))
        } else {
            settings.update { $0.defaultOptions = option.toggled($0.defaultOptions) }
        }
    }

    private func setHotKeyEnabled(_ enabled: Bool) {
        guard isStarted else { return }
        if enabled, hotKey == nil {
            hotKey = HotKey(combo: Self.hotKeyCombo) { [weak self] in self?.toggleSession() }
            if hotKey == nil { NSLog("XCast Keep Awake: could not register \(Self.hotKeyCombo.displayString)") }
        } else if !enabled {
            hotKey = nil
        }
    }

    public func livePills() -> [ModuleLivePill] {
        guard let current = sessions.session else { return [] }
        let title = current.remaining.map(AwakeFormat.countdown) ?? "Awake"
        return [
            ModuleLivePill(
                id: "awake-active",
                moduleID: id,
                title: title,
                subtitle: current.kind.title,
                symbol: "bolt.fill",
                tint: XCastAccent.awake,
                priority: 60,
                openAction: { [weak self] in
                    guard let self else { return }
                    self.context.host.openWorkspace(self.id)
                },
                quickAction: { [weak self] in
                    self?.endSessionByUser()
                    return "Your Mac can sleep again"
                },
                quickActionSymbol: "xmark",
                quickActionHelp: "End Keep Awake Session"
            )
        ]
    }

    public func workspace() -> ModuleWorkspace? {
        ModuleWorkspace(
            id: id,
            title: "Keep Awake",
            symbol: symbol,
            tint: XCastAccent.awake,
            subtitle: "Prevent sleep for a duration, while an app runs, or via triggers",
            footerHints: [
                HostedEditor.FooterHint(keys: "⌘,", label: "Settings")
            ],
            makeView: { [self] in AnyView(AwakeWorkspaceView(awake: self)) }
        )
    }

    public func menuItems() -> [NSMenuItem] {
        statusMenu.map { [$0.makeEmbeddedMenuItem()] } ?? []
    }

    public func settingsView() -> AnyView? {
        AnyView(AwakeSettingsView(awake: self))
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.notifications, reason: "Tell you when a session starts, is about to end, or ends.", required: false),
            ModulePermission(.location, reason: "Read the Wi-Fi network name for Wi-Fi triggers.", required: false),
        ]
    }
}
