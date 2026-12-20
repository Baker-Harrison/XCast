import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class SwitcherModule: XCastModule {
    public let id = "switcher"
    public let name = "Window Switcher"
    public let summary = "Switch between every window across Spaces with ⌥⇥, with thumbnails, or by typing its title in the launcher."
    public let symbol = "macwindow.on.rectangle"
    public let color = Color.indigo

    let context: ModuleContext
    let prefs: SwitcherPreferences
    let windows: WindowManager
    let livePreview: LivePreview
    let taps: EventTaps
    let systemKeys: SystemSwitcherKeys
    private(set) lazy var gestures = GestureRecognizer(prefs: prefs, gate: taps.gate) { [unowned self] in self.switcher }
    private var switcherStorage: Switcher?
    private var status: SwitcherStatusMenu?
    private(set) var coreStarted = false
    private var cancellables = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var watchdog: Timer?

    public convenience init(context: ModuleContext) {
        self.init(context: context, systemKeys: SystemSwitcherKeys())
    }

    init(context: ModuleContext, systemKeys: SystemSwitcherKeys) {
        self.context = context
        prefs = SwitcherSettings.store(in: context.preferences)
        windows = WindowManager(prefs: prefs, context: context)
        livePreview = LivePreview(thumbnails: windows.thumbnails, context: context)
        taps = EventTaps(prefs: prefs)
        self.systemKeys = systemKeys
        taps.onKey = { [weak self] in self?.switcher.handle($0) ?? false }
        taps.onTouches = { [weak self] in self?.gestures.handle($0) }
    }

    var switcher: Switcher {
        if let switcherStorage { return switcherStorage }
        let created = Switcher(preferences: prefs, windows: windows, livePreview: livePreview, gate: taps.gate)
        switcherStorage = created
        return created
    }

    public func start() {
        guard status == nil else { return }
        status = SwitcherStatusMenu(module: self)
        prefs.changes
            .receive(on: RunLoop.main)
            .sink { [weak self] old, new in self?.apply(old: old, new: new) }
            .store(in: &cancellables)
        wakeObserver = MainThread.observe(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter) { [weak self] in
            guard let self, self.coreStarted else { return }
            self.checkKeyboard()
        }
        checkKeyboard()
        watchdog = MainThread.repeating(every: 3, tolerance: 1) { [weak self] in self?.checkKeyboard() }
    }

    private func checkKeyboard() {
        guard context.isGranted(.accessibility) else {
            systemKeys.restoreAll()
            if coreStarted { stopCore() }
            return
        }
        if coreStarted && taps.keyboardReady { return }
        guard taps.start() else {
            systemKeys.restoreAll()
            taps.stop()
            return
        }
        if !coreStarted {
            coreStarted = true
            windows.start()
            windows.thumbnails.setBackgroundCapture(prefs.value.captureInBackground)
        }
        systemKeys.update(for: prefs.value.shortcuts)
    }

    public func stop() {
        guard status != nil else { return }
        watchdog?.invalidate()
        watchdog = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        cancellables.removeAll()
        if coreStarted { stopCore() }
        status = nil
    }

    private func stopCore() {
        switcherStorage?.cancel()
        taps.stop()
        systemKeys.restoreAll()
        windows.thumbnails.setBackgroundCapture(false)
        livePreview.stop()
        windows.stop()
        coreStarted = false
    }

    public func releaseMemory() {
        guard coreStarted else { return }
        switcherStorage?.releaseMemory()
        ImageCache.purge()
        windows.nonWindows.removeAll()
        if !prefs.value.captureInBackground { windows.thumbnails.purgeCaches(includeMinimized: true) }
        for app in windows.apps.values { app.iconCache.removeAll() }
    }

    func apply(old: SwitcherSettings, new: SwitcherSettings) {
        guard coreStarted else { return }
        if old.shortcuts != new.shortcuts {
            if taps.keyboardReady { systemKeys.update(for: new.shortcuts) } else { systemKeys.restoreAll() }
            taps.gate.setTriggers(new.shortcuts)
        }
        if old.gesture != new.gesture { taps.updateGestureTap() }
        if old.captureInBackground != new.captureInBackground { windows.thumbnails.setBackgroundCapture(new.captureInBackground) }
    }

    func showSwitcherSoon(after delay: TimeInterval) {
        guard coreStarted else { context.host.openPermissions(); return }
        MainThread.after(delay) { [weak self] in self?.switcher.showFromMenu() }
    }

    public func menuItems() -> [NSMenuItem] {
        guard let status else { return [] }
        return [submenu(delegate: status)]
    }

    public func settingsView() -> AnyView? {
        AnyView(SwitcherSettingsView(module: self))
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.accessibility, reason: "Listen for the switcher shortcuts, list windows on every Space and focus them."),
            ModulePermission(.screenRecording, reason: "Show window thumbnails and previews in the switcher.", required: false),
        ]
    }
}
