import AppKit
import Combine
import SwiftUI
import XCastKit

/// Window Switcher (formerly the standalone AltTab app): Windows-style ⌥⇥ switching between
/// every window across Spaces, with thumbnails, plus window search from the launcher.
@MainActor
public final class SwitcherModule: XCastModule {
    public let id = "switcher"
    public let name = "Window Switcher"
    public let summary = "Switch between every window across Spaces with ⌥⇥, with thumbnails, or by typing its title in the launcher."
    public let symbol = "macwindow.on.rectangle"
    public let color = Color.indigo

    private var status: StatusController?
    private var coreStarted = false
    private var cancellables = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var watchdog: Timer?

    private var prefs: Preferences { .shared }

    public nonisolated init() {}

    // MARK: Lifecycle

    public func start() {
        guard status == nil else { return }
        status = StatusController()

        prefs.changes
            .receive(on: DispatchQueue.main)
            .sink { [weak self] old, new in
                MainActor.assumeIsolated { self?.apply(old: old, new: new) }
            }
            .store(in: &cancellables)

        // Waking from sleep can disable event taps.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.coreStarted else { return }
                EventTaps.shared.start()
            }
        }

        if AX.isTrusted {
            startCore()
        } else {
            // Waits for Accessibility, then stops. The tap re-enables itself when macOS times it
            // out, and the wake observer re-asserts it, so nothing needs to poll after that.
            let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, AX.isTrusted else { return }
                    self.startCore()
                }
            }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            watchdog = timer
        }
    }

    private func startCore() {
        guard !coreStarted else { return }
        coreStarted = true
        watchdog?.invalidate()
        watchdog = nil
        WindowManager.shared.start()
        _ = Switcher.shared
        if !EventTaps.shared.start() {
            NSLog("XCast Window Switcher: could not create the keyboard event tap; check Accessibility permission.")
        }
        SymbolicHotKeys.update(for: prefs.s.shortcuts)
        ThumbnailService.shared.setBackgroundCapture(prefs.s.captureInBackground)
    }

    public func stop() {
        guard status != nil else { return }
        watchdog?.invalidate()
        watchdog = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        cancellables.removeAll()
        if coreStarted {
            Switcher.shared.cancel()
            EventTaps.shared.stop()
            // Gives ⌘⇥ back to macOS if a shortcut had taken it over.
            SymbolicHotKeys.restoreAll()
            ThumbnailService.shared.setBackgroundCapture(false)
            LivePreview.shared.stop()
            WindowManager.shared.stop()
            coreStarted = false
        }
        status = nil
    }

    private func apply(old: Settings, new: Settings) {
        guard coreStarted else { return }
        if old.shortcuts != new.shortcuts {
            SymbolicHotKeys.update(for: new.shortcuts)
            EventTaps.gate.setTriggers(new.shortcuts)
        }
        if old.gesture != new.gesture { EventTaps.shared.updateGestureTap() }
        if old.captureInBackground != new.captureInBackground { ThumbnailService.shared.setBackgroundCapture(new.captureInBackground) }
    }

    // MARK: Launcher

    private static let keywords = ["alttab", "alt tab", "alt-tab", "switcher", "windows", "window", "switch", "focus",
                                   "spaces", "cmd tab", "command tab", "expose", "mission control"]

    public func commands() -> [ModuleCommand] {
        var list: [ModuleCommand] = []
        let count = coreStarted ? WindowManager.shared.launcherWindows().count : 0
        list.append(ModuleCommand(id: "switch", title: "Switch to Window",
                                  subtitle: coreStarted ? "\(count) window\(count == 1 ? "" : "s") across all Spaces" : "Needs Accessibility access",
                                  symbol: "macwindow.on.rectangle", color: color, keywords: Self.keywords + ["find", "search", "go to"],
                                  action: .list(title: "Switch to Window", placeholder: "Search windows…") { [weak self] in
            self?.windowCommands() ?? []
        }))
        list.append(command("show", "Show Window Switcher", subtitle: shortcutHint, symbol: "rectangle.grid.2x2",
                            keywords: Self.keywords + ["thumbnails", "show"]) { [weak self] in
            guard let self, self.coreStarted else { XCastHost.openPermissions(); return nil }
            // Wait for the launcher to close so the switcher isn't hidden by it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { Switcher.shared.showFromMenu() }
            }
            return nil
        })
        list.append(command("settings", "Window Switcher Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "shortcuts", "exceptions"]) { [weak self] in
            self?.openSettings()
            return nil
        })
        return list
    }

    /// Typing part of a window title (or an app name) in the main search finds its windows.
    public func results(for query: String) -> [ModuleCommand] {
        guard coreStarted, query.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        let windows = WindowManager.shared.launcherWindows()
        let candidates = windows.map { WindowSearch.Candidate(title: $0.title, appName: $0.app.name) }
        return WindowSearch.rank(query, candidates, limit: 4).map { windowCommand(windows[$0], prefix: "result") }
    }

    private var shortcutHint: String? {
        guard let first = prefs.s.shortcuts.first(where: { $0.enabled && $0.nextKey.isSet }) else { return nil }
        return "Or hold \(KeyCombo.modifierSymbols(first.holdFlags)) and press \(first.nextKey.display)"
    }

    private func windowCommands() -> [ModuleCommand] {
        guard coreStarted else {
            return [command("grant", "Allow Accessibility Access", subtitle: "Window Switcher needs it to see and focus windows",
                            symbol: "exclamationmark.triangle.fill") {
                XCastHost.openPermissions()
                return nil
            }]
        }
        // Validate the cached model once when the list opens (no thumbnails).
        WindowManager.shared.refreshForShow()
        var windows = WindowManager.shared.launcherWindows()
        // Like ⌥⇥: the window you were just in goes last, so the first row is the previous one.
        if let current = WindowManager.shared.frontmostWindow, let i = windows.firstIndex(where: { $0 === current }), windows.count > 1 {
            windows.append(windows.remove(at: i))
        }
        return windows.map { windowCommand($0, prefix: "win") }
    }

    private func windowCommand(_ w: Window, prefix: String) -> ModuleCommand {
        let title = w.title.isEmpty ? w.app.name : w.title
        var status: [String] = []
        if w.isMinimized { status.append("Minimized") }
        if w.app.isHidden { status.append("Hidden") }
        if w.isFullscreen { status.append("Full Screen") }
        if let n = w.spaceNumber, !Spaces.isSingleSpace { status.append("Space \(n)") }
        let appName = w.app.name
        let wid = w.windowId
        func live() -> Window? { WindowManager.shared.windows[wid] }
        return ModuleCommand(
            id: "\(prefix)-\(wid)", title: title, subtitle: appName, symbol: "macwindow", color: color,
            iconPath: w.app.runningApp.bundleURL?.path, keywords: [appName, w.app.bundleId ?? ""].filter { !$0.isEmpty },
            accessory: status.isEmpty ? "Window" : status.joined(separator: " · "),
            action: .run {
                guard let w = live() else { return "That window is gone" }
                WindowManager.shared.markFocused(w)
                w.focus()
                return nil
            },
            extraActions: [
                ModuleAction("Close Window", symbol: "xmark.square") {
                    guard let w = live() else { return nil }
                    w.close()
                    return "Closed “\(title)”"
                },
                ModuleAction("Minimize Window", symbol: "minus.square") {
                    guard let w = live() else { return nil }
                    w.toggleMinimize()
                    return w.isMinimized ? "Minimized “\(title)”" : "Restored “\(title)”"
                },
                ModuleAction("Hide \(appName)", symbol: "eye.slash") {
                    live()?.toggleHideApp()
                    return nil
                },
                ModuleAction("Quit \(appName)", symbol: "power") {
                    guard let w = live() else { return nil }
                    if w.app.bundleId == "com.apple.finder" { return "Finder can’t be quit" }
                    w.quitApp()
                    return "Quit \(appName)"
                },
            ])
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                      keywords: keywords, action: .run(run))
    }

    // MARK: Menu and settings

    public func menuItems() -> [NSMenuItem] {
        guard let status else { return [] }
        return [status.makeEmbeddedMenuItem()]
    }

    public func settingsView() -> AnyView? {
        AnyView(SwitcherSettingsView())
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.accessibility, reason: "Listen for the switcher shortcuts, list windows on every Space and focus them."),
            ModulePermission(.screenRecording, reason: "Show window thumbnails and previews in the switcher.", required: false),
        ]
    }
}
