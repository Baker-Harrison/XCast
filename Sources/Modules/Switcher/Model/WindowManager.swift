import AppKit
import XCastKit
import ApplicationServices
import Synchronization

private func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    let name = notification as String
    let pid = pid_t(Int(bitPattern: refcon))
    MainThread.fromMainRunLoop { WindowManager.shared.handle(notification: name, element: element, pid: pid) }
}

final class AppAXChannel: Sendable {
    let pid: pid_t
    let element: AXUIElement
    private let queue: DispatchQueue
    private let state = Mutex(ChannelState())

    private struct ChannelState {
        var observer: AXObserver?
        var observedWindows = Set<CGWindowID>()
        var backoffUntil: CFAbsoluteTime = 0
    }

    private static let target = DispatchQueue(label: "ax.apps", qos: .userInitiated, attributes: .concurrent)

    init(pid: pid_t, element: AXUIElement) {
        self.pid = pid
        self.element = element
        queue = DispatchQueue(label: "ax.app.\(pid)", qos: .userInitiated, target: Self.target)
    }

    var hasObserver: Bool { state.withLock { $0.observer != nil } }

    func run(optional: Bool = false, _ work: @escaping @Sendable (AppAXChannel) -> Void) {
        queue.async { [self] in
            let start = CFAbsoluteTimeGetCurrent()
            if optional && start < state.withLock({ $0.backoffUntil }) { return }
            work(self)
            let end = CFAbsoluteTimeGetCurrent()
            if end - start > 0.5 { state.withLock { $0.backoffUntil = end + 30 } }
        }
    }

    func attachObserver(notifications: [String]) {
        guard !hasObserver else { return }
        var observer: AXObserver?
        guard AXObserverCreate(pid, axCallback, &observer) == .success, let obs = observer else { return }
        let refcon = UnsafeMutableRawPointer(bitPattern: Int(pid))
        var ok = false
        for n in notifications where AXObserverAddNotification(obs, element, n as CFString, refcon) == .success { ok = true }
        guard ok else { return }
        state.withLock { $0.observer = obs }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    }

    func detachObserver() {
        guard let obs = state.withLock({ s -> AXObserver? in
            let o = s.observer
            s.observer = nil
            return o
        }) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    }

    func observeWindow(_ window: AXUIElement, wid: CGWindowID, notifications: [String]) {
        guard let obs = state.withLock({ s -> AXObserver? in
            guard let o = s.observer, s.observedWindows.insert(wid).inserted else { return nil }
            return o
        }) else { return }
        let refcon = UnsafeMutableRawPointer(bitPattern: Int(pid))
        for n in notifications { AXObserverAddNotification(obs, window, n as CFString, refcon) }
    }

    func forgetWindow(_ wid: CGWindowID) {
        state.withLock { _ = $0.observedWindows.remove(wid) }
    }
}

/// Hashable wrapper so AX elements can key a dictionary (CFHash/CFEqual are local, no IPC).
struct AXKey: Hashable, Sendable {
    let element: AXUIElement
    static func == (a: AXKey, b: AXKey) -> Bool { CFEqual(a.element, b.element) }
    func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
}

/// Attributes of a window read off the main thread.
struct WindowSnapshot: Sendable {
    let element: AXUIElement
    let wid: CGWindowID
    let title: String
    let minimized: Bool
    let fullscreen: Bool
    let frame: CGRect

    /// Blocking AX reads; call on the app's queue.
    init(_ el: AXUIElement, wid: CGWindowID) {
        element = el
        self.wid = wid
        title = el.title ?? ""
        minimized = el.isMinimized
        fullscreen = el.isFullscreen
        frame = CGRect(origin: el.position ?? .zero, size: el.size ?? .zero)
    }
}

/// Tracks running applications and their windows, plus focus/creation order.
///
/// Efficiency rules: the model lives on the main thread, but every AX call (an IPC round-trip to the
/// target app that can block for up to the AX timeout) runs on that app's own serial queue. Window
/// geometry, layers and visibility come from the window server in one batched call when the switcher
/// opens, instead of observing every move/resize.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private(set) var apps: [pid_t: Application] = [:]
    private(set) var windows: [CGWindowID: Window] = [:]
    private var byElement: [AXKey: CGWindowID] = [:]
    /// Apps that were background-only when first seen; re-checked when the app list changes.
    private var prohibited: [pid_t: NSRunningApplication] = [:]
    /// Frontmost app, from activation notifications.
    private(set) var frontPid: pid_t?
    /// AX elements recently found not to be windows (e.g. menu-bar extras that keep taking focus),
    /// so repeated notifications for them don't trigger repeated IPC.
    private var nonWindows: [AXKey: CFAbsoluteTime] = [:]
    private var focusCounter = 1
    private var creationCounter = 1
    private let ownPid = ProcessInfo.processInfo.processIdentifier
    var onChange: (() -> Void)?
    private var changeScheduled = false
    private var started = false
    private var observerTokens: [NSObjectProtocol] = []

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXTitleChangedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    var isStarted: Bool { started }

    func start() {
        guard !started else { return }
        started = true
        AX.setGlobalTimeout(1.0)
        Spaces.refresh()
        let nc = NSWorkspace.shared.notificationCenter
        let runningApp: @Sendable (Notification) -> NSRunningApplication? = {
            $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }
        observerTokens.append(MainThread.observe(NSWorkspace.didLaunchApplicationNotification, in: nc, extract: runningApp) { [weak self] app in
            if let app { self?.addApp(app, initial: false) }
        })
        observerTokens.append(MainThread.observe(NSWorkspace.didTerminateApplicationNotification, in: nc, extract: runningApp) { [weak self] app in
            if let app { self?.removeApp(app.processIdentifier) }
        })
        observerTokens.append(MainThread.observe(NSWorkspace.didActivateApplicationNotification, in: nc, extract: runningApp) { [weak self] app in
            if let app { self?.appActivated(app) }
        })
        observerTokens.append(MainThread.observe(NSWorkspace.activeSpaceDidChangeNotification, in: nc) { [weak self] in
            Spaces.refresh()
            self?.refreshFromWindowServer()
        })
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            let hidden = name == NSWorkspace.didHideApplicationNotification
            observerTokens.append(MainThread.observe(name, in: nc, extract: runningApp) { [weak self] running in
                guard let self, let running, let app = self.apps[running.processIdentifier] else { return }
                app.isHidden = hidden
                self.notifyChange()
            })
        }
        // Apps launched as background-only that later become regular are picked up here.
        NSWorkspace.shared.addObserver(KVOHelper.shared, forKeyPath: "runningApplications", options: [.new], context: nil)

        for app in NSWorkspace.shared.runningApplications { addApp(app, initial: true) }
        frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        seedInitialOrder()
        if let front = NSWorkspace.shared.frontmostApplication { appActivated(front) }
    }

    /// Undoes `start`: removes every workspace and AX observer and forgets all apps and windows.
    func stop() {
        guard started else { return }
        started = false
        let nc = NSWorkspace.shared.notificationCenter
        observerTokens.forEach(nc.removeObserver)
        observerTokens = []
        NSWorkspace.shared.removeObserver(KVOHelper.shared, forKeyPath: "runningApplications")
        for pid in Array(apps.keys) { removeApp(pid) }
        prohibited = [:]
        nonWindows = [:]
        byElement = [:]
        windows = [:]
        frontPid = nil
    }

    // MARK: Apps

    /// Called when NSWorkspace's app list changes.
    func runningAppsChanged(inserted: [NSRunningApplication]) {
        guard started else { return }
        for app in inserted { addApp(app, initial: false) }
        for (pid, app) in prohibited where app.isTerminated || app.activationPolicy != .prohibited {
            prohibited.removeValue(forKey: pid)
            if !app.isTerminated { addApp(app, initial: false) }
        }
    }

    private func addApp(_ running: NSRunningApplication, initial: Bool) {
        let pid = running.processIdentifier
        guard started, pid != ownPid, pid > 0, apps[pid] == nil else { return }
        // Background-only agents never have user-facing windows.
        guard running.activationPolicy != .prohibited else { prohibited[pid] = running; return }
        guard !Application.isXPCService(running) else { return }
        prohibited.removeValue(forKey: pid)
        let app = Application(running)
        apps[pid] = app
        observe(app)
        discoverWindows(app, bruteForce: initial)
        // Freshly launched apps often aren't AX-ready yet; retry a few times.
        if !initial {
            Task { [weak self] in
                var elapsed = 0.0
                for delay in [0.5, 1.5, 4.0] {
                    try? await Task.sleep(for: .seconds(delay - elapsed))
                    elapsed = delay
                    guard let self, let a = self.apps[pid], a === app else { return }
                    self.observe(a)
                    self.discoverWindows(a, bruteForce: false)
                }
            }
        }
        notifyChange()
    }

    private func removeApp(_ pid: pid_t) {
        prohibited.removeValue(forKey: pid)
        guard let app = apps.removeValue(forKey: pid) else { return }
        app.ax.run { $0.detachObserver() }
        for (wid, w) in windows where w.app === app { removeWindow(wid, reason: "app quit") }
        notifyChange()
    }

    private func observe(_ app: Application) {
        let notifications = Self.appNotifications
        app.ax.run { $0.attachObserver(notifications: notifications) }
    }

    private func discoverWindows(_ app: Application, bruteForce: Bool) {
        let running = app.runningApp
        let windowNotifications = Self.windowNotifications
        app.ax.run { [weak self] channel in
            var snaps: [WindowSnapshot] = []
            var seen = Set<CGWindowID>()
            for w in channel.element.windows where w.isActualWindow(app: running) {
                if let wid = w.windowId, seen.insert(wid).inserted { snaps.append(WindowSnapshot(w, wid: wid)) }
            }
            if bruteForce, PrivateAPI.canCreateRemoteTokens, running.activationPolicy == .regular {
                let deadline = CFAbsoluteTimeGetCurrent() + 0.15
                for elementId in UInt64(0)..<1000 {
                    if CFAbsoluteTimeGetCurrent() > deadline { break }
                    guard let el = PrivateAPI.axElement(pid: channel.pid, elementId: elementId) else { continue }
                    guard el.isActualWindow(app: running), let wid = el.windowId, seen.insert(wid).inserted else { continue }
                    snaps.append(WindowSnapshot(el, wid: wid))
                }
            }
            for s in snaps { channel.observeWindow(s.element, wid: s.wid, notifications: windowNotifications) }
            guard !snaps.isEmpty else { return }
            Task { @MainActor in
                guard let self, self.apps[app.pid] === app else { return }
                for s in snaps { self.register(s, app: app) }
                self.notifyChange()
            }
        }
    }

    @discardableResult
    private func register(_ s: WindowSnapshot, app: Application) -> Window {
        if let existing = windows[s.wid] { return existing }
        let w = Window(windowId: s.wid, axElement: s.element, app: app)
        w.title = s.title
        w.isMinimized = s.minimized
        w.isFullscreen = s.fullscreen
        w.frame = s.frame
        w.spaceIds = Spaces.spaces(for: s.wid)
        w.creationOrder = creationCounter
        creationCounter += 1
        windows[s.wid] = w
        byElement[AXKey(element: s.element)] = s.wid
        return w
    }

    private func removeWindow(_ wid: CGWindowID, reason: String = "") {
        guard let w = windows.removeValue(forKey: wid) else { return }
        if let el = w.axElement { byElement.removeValue(forKey: AXKey(element: el)) }
        if w.app.focusedWindowId == wid { w.app.focusedWindowId = nil; w.app.focusKnown = false }
        w.app.ax.forgetWindow(wid)
        ThumbnailService.shared.forget(wid)
    }

    /// Initial focus order from the current window-server z-order, and creation order from window ids.
    private func seedInitialOrder() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.started else { return }
            let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
            let zOrder = onScreen.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
            let sortedByCreation = self.windows.values.sorted { $0.windowId < $1.windowId }
            for (i, w) in sortedByCreation.enumerated() { w.creationOrder = i + 1 }
            self.creationCounter = sortedByCreation.count + 1
            // Visible windows are ranked by z-order; others (other Spaces, minimized) rank below them.
            let base = zOrder.count + 1
            for w in sortedByCreation { w.lastFocusOrder = 1 }
            for (i, wid) in zOrder.enumerated() { self.windows[wid]?.lastFocusOrder = base - i }
            var appMax: [pid_t: Int] = [:]
            for w in self.windows.values { appMax[w.app.pid] = max(appMax[w.app.pid] ?? 0, w.lastFocusOrder) }
            for app in self.apps.values { app.lastFocusOrder = appMax[app.pid] ?? 0 }
            self.focusCounter = base + 1
            if let front = NSWorkspace.shared.frontmostApplication { self.appActivated(front) }
            self.notifyChange()
        }
    }

    // MARK: Notifications

    /// AX observer callback (main thread). Only local work happens here; IPC goes to the app's queue.
    func handle(notification: String, element: AXUIElement, pid: pid_t) {
        guard let app = apps[pid] else { return }
        switch notification {
        case kAXUIElementDestroyedNotification:
            if let wid = byElement[AXKey(element: element)] {
                removeWindow(wid, reason: "destroyed")
                notifyChange()
            }
        case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
            if let wid = byElement[AXKey(element: element)], let w = windows[wid] {
                w.isMinimized = notification == kAXWindowMiniaturizedNotification
                if !w.isMinimized { bumpFocus(w) }
                notifyChange()
            }
        case kAXTitleChangedNotification:
            guard let wid = byElement[AXKey(element: element)] else { return }
            app.ax.run { [weak self] _ in
                guard let title = element.title else { return }
                Task { @MainActor in
                    guard let self, let w = self.windows[wid], w.title != title else { return }
                    w.title = title
                    self.notifyChange()
                }
            }
        case kAXWindowCreatedNotification:
            let key = AXKey(element: element)
            if byElement[key] != nil || isKnownNonWindow(key) { return }
            resolve(element, app: app) { [weak self] w in
                if let w, w.lastFocusOrder == 0 { self?.bumpFocus(w) }
            }
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            let key = AXKey(element: element)
            if let wid = byElement[key], let w = windows[wid] {
                focusChanged(app, to: w)
            } else if isKnownNonWindow(key) {
                focusChanged(app, to: nil)
            } else {
                resolve(element, app: app) { [weak self] w in self?.focusChanged(app, to: w) }
            }
        default: break
        }
    }

    /// Reads and registers an unknown AX element off the main thread; `done` gets the window, or nil if it isn't one.
    private func resolve(_ element: AXUIElement, app: Application, done: @escaping @MainActor @Sendable (Window?) -> Void) {
        let running = app.runningApp
        let windowNotifications = Self.windowNotifications
        app.ax.run { [weak self] channel in
            var snap: WindowSnapshot?
            if let wid = element.windowId, element.isActualWindow(app: running) {
                snap = WindowSnapshot(element, wid: wid)
                channel.observeWindow(element, wid: wid, notifications: windowNotifications)
            }
            Task { @MainActor in
                guard let self, self.apps[app.pid] === app else { return }
                guard let snap else {
                    if self.nonWindows.count > 256 { self.nonWindows.removeAll() }
                    self.nonWindows[AXKey(element: element)] = CFAbsoluteTimeGetCurrent()
                    done(nil)
                    return
                }
                let isNew = self.windows[snap.wid] == nil
                done(self.register(snap, app: app))
                if isNew { self.notifyChange() }
            }
        }
    }

    /// Elements can turn into real windows shortly after creation, so negative results expire.
    private func isKnownNonWindow(_ key: AXKey) -> Bool {
        guard let t = nonWindows[key] else { return false }
        return CFAbsoluteTimeGetCurrent() - t < 3
    }

    private func focusChanged(_ app: Application, to w: Window?) {
        let changed = !app.focusKnown || app.focusedWindowId != w?.windowId
        app.focusedWindowId = w?.windowId
        app.focusKnown = true
        if let w, frontPid == app.pid {
            bumpFocus(w)
            notifyChange()
        } else if changed {
            notifyChange()
        }
    }

    private func appActivated(_ running: NSRunningApplication) {
        guard started else { return }
        let pid = running.processIdentifier
        frontPid = pid
        guard pid != ownPid else { return }
        if apps[pid] == nil { addApp(running, initial: false) }
        guard let app = apps[pid] else { return }
        app.isHidden = false
        app.lastFocusOrder = focusCounter
        focusCounter += 1
        if let wid = app.focusedWindowId, let w = windows[wid] { bumpFocus(w) }
        notifyChange()
        app.ax.run { [weak self] channel in
            let fw = channel.element.focusedWindow
            let wid = fw?.windowId
            let regular = running.activationPolicy == .regular
            Task { @MainActor in
                guard let self, self.apps[pid] === app else { return }
                if app.isRegular != regular { app.isRegular = regular; self.notifyChange() }
                guard let fw, let wid else { app.focusedWindowId = nil; app.focusKnown = true; return }
                if let w = self.windows[wid] {
                    if app.focusedWindowId != wid { self.focusChanged(app, to: w) }
                } else {
                    self.resolve(fw, app: app) { [weak self] w in self?.focusChanged(app, to: w) }
                }
            }
        }
    }

    private func bumpFocus(_ w: Window) {
        w.lastFocusOrder = focusCounter
        w.app.lastFocusOrder = focusCounter
        focusCounter += 1
    }

    /// Record a focus that we initiated ourselves so ordering is right even before AX notifications arrive.
    func markFocused(_ w: Window) {
        if w.isWindowless { w.app.lastFocusOrder = focusCounter; focusCounter += 1 } else { bumpFocus(w) }
    }

    private func notifyChange() {
        guard !changeScheduled else { return }
        changeScheduled = true
        Task { [weak self] in
            self?.changeScheduled = false
            self?.onChange?()
        }
    }

    // MARK: Refresh

    /// Updates frames, layers, Spaces and tab state of all tracked windows from the window server,
    /// in one batched call for just our windows. Removes windows that no longer exist.
    private func refreshFromWindowServer() {
        guard !windows.isEmpty else { return }
        let ids = Array(windows.keys)
        var ptrs: [UnsafeRawPointer?] = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let arr = CFArrayCreate(nil, &ptrs, ptrs.count, nil)
        guard let infos = CGWindowListCreateDescriptionFromArray(arr) as? [[CFString: Any]] else { return }
        var changed = false
        var alive = Set<CGWindowID>(minimumCapacity: infos.count)
        for info in infos {
            guard let wid = (info[kCGWindowNumber] as? NSNumber)?.uint32Value, let w = windows[wid] else { continue }
            alive.insert(wid)
            let layer = (info[kCGWindowLayer] as? NSNumber)?.intValue ?? 0
            let onScreen = (info[kCGWindowIsOnscreen] as? NSNumber)?.boolValue ?? false
            if let b = info[kCGWindowBounds], let frame = CGRect(dictionaryRepresentation: b as! CFDictionary),
               frame.width > 0, frame.height > 0, frame != w.frame {
                w.frame = frame
                changed = true
            }
            let spaces = Spaces.spaces(for: wid)
            // A window on a visible space that is neither minimized, hidden nor on-screen is a background tab.
            if spaces != w.spaceIds || layer != w.layer { changed = true }
            w.spaceIds = spaces
            w.layer = layer
            let tabbed = !onScreen && !w.isMinimized && !w.app.isHidden && !w.isFullscreen && w.isOnVisibleSpace
            if tabbed != w.isTabbed { w.isTabbed = tabbed; changed = true }
        }
        for wid in ids where !alive.contains(wid) {
            removeWindow(wid, reason: "not in window server")
            changed = true
        }
        if changed { notifyChange() }
    }

    /// Validates the model right before the switcher shows: synchronous window-server refresh, plus
    /// throttled async AX re-reads (per app, skipping apps that recently failed to answer).
    func refreshForShow() {
        Spaces.refresh()
        refreshFromWindowServer()
        let now = CFAbsoluteTimeGetCurrent()
        var byApp: [pid_t: [(CGWindowID, AXUIElement)]] = [:]
        for w in windows.values { if let el = w.axElement { byApp[w.app.pid, default: []].append((w.windowId, el)) } }
        for app in apps.values where now - app.lastAXRefresh > 2 {
            app.lastAXRefresh = now
            let known = byApp[app.pid] ?? []
            let knownIds = Set(known.map(\.0))
            let running = app.runningApp
            let windowNotifications = Self.windowNotifications
            app.ax.run(optional: true) { [weak self] channel in
                let hidden = running.isHidden, regular = running.activationPolicy == .regular
                let updates = known.map { wid, el in (wid, el.title, el.isMinimized, el.isFullscreen) }
                var fresh: [WindowSnapshot] = []
                for el in channel.element.windows {
                    guard let wid = el.windowId, !knownIds.contains(wid), el.isActualWindow(app: running) else { continue }
                    fresh.append(WindowSnapshot(el, wid: wid))
                    channel.observeWindow(el, wid: wid, notifications: windowNotifications)
                }
                Task { @MainActor in
                    guard let self, self.apps[app.pid] === app else { return }
                    var changed = false
                    if app.isHidden != hidden || app.isRegular != regular {
                        app.isHidden = hidden; app.isRegular = regular; changed = true
                    }
                    for (wid, title, mini, full) in updates {
                        guard let w = self.windows[wid] else { continue }
                        let t = title ?? w.title
                        if w.title != t || w.isMinimized != mini || w.isFullscreen != full { changed = true }
                        w.title = t; w.isMinimized = mini; w.isFullscreen = full
                    }
                    for s in fresh where self.windows[s.wid] == nil {
                        self.register(s, app: app)
                        changed = true
                    }
                    if changed { self.notifyChange() }
                }
            }
        }
        Badges.refresh(apps: Array(apps.values))
    }

    // MARK: Queries

    /// The frontmost app's focused window, as tracked from AX notifications (no IPC).
    var frontmostWindow: Window? {
        guard let pid = frontPid, let app = apps[pid] else { return nil }
        if app.focusKnown { return app.focusedWindowId.flatMap { windows[$0] } }
        // Not heard yet: assume its most recently focused visible window.
        return windows.values.filter { $0.app === app && !$0.isMinimized && $0.isOnVisibleSpace }.max { $0.lastFocusOrder < $1.lastFocusOrder }
    }

    /// Every real window across Spaces for the launcher, most recently focused first. Reads only the
    /// cached model (no AX or window-server calls), so it's cheap enough to run on every keystroke.
    func launcherWindows() -> [Window] {
        var all = ShortcutConfig()
        all.windowlessApps = .hide
        all.orderBy = .recentlyFocused
        return list(for: all, screen: nil)
    }

    func list(for shortcut: ShortcutConfig, screen: NSScreen?) -> [Window] {
        let prefs = Preferences.shared.s
        let exceptions = prefs.exceptions

        func hiddenByException(_ app: Application, title: String?, windowless: Bool) -> Bool {
            exceptions.contains { rule in
                guard rule.matches(bundleId: app.bundleId, title: windowless ? nil : title) else { return false }
                switch rule.hide {
                case .dontHide: return false
                case .always: return true
                case .whenNoOpenWindow: return windowless
                }
            }
        }

        func appAllowed(_ app: Application) -> Bool {
            switch shortcut.appsToShow {
            case .all: return true
            case .activeApp: return app.pid == frontPid
            case .nonActiveApps: return app.pid != frontPid
            }
        }

        var primary: [Window] = []
        var atEnd: [Window] = []

        func place(_ w: Window, _ policies: [ShowPolicy]) {
            if policies.contains(.hide) { return }
            if policies.contains(.showAtEnd) { atEnd.append(w) } else { primary.append(w) }
        }

        let screenUuid = screen.flatMap(Screens.uuid)
        var pidsWithWindows = Set<pid_t>()
        for w in windows.values {
            guard apps[w.app.pid] != nil else { continue }
            if w.frame.width < 40 || w.frame.height < 40, !w.isMinimized { continue }
            // Floating panels/HUDs live above the normal layer; never-shown windows belong to no Space.
            if w.layer != 0 { continue }
            if w.spaceIds.isEmpty && !w.isMinimized && !w.app.isHidden { continue }
            pidsWithWindows.insert(w.app.pid)
            guard appAllowed(w.app), !hiddenByException(w.app, title: w.title, windowless: false) else { continue }
            switch shortcut.spacesToShow {
            case .all: break
            case .visible: if !w.isOnVisibleSpace { continue }
            case .nonVisible: if w.isOnVisibleSpace { continue }
            }
            if shortcut.screensToShow == .showingSwitcher, let screen {
                if let s = Screens.screen(forAXRect: w.frame) {
                    if s != screen { continue }
                } else if let uuid = screenUuid, let sp = w.spaceIds.first, let d = Spaces.displayForSpace[sp], d != uuid { continue }
            }
            if shortcut.tabs == .singleWindowForAllTabs && w.isTabbed { continue }
            var policies: [ShowPolicy] = []
            if w.isMinimized { policies.append(shortcut.minimizedWindows) }
            if w.app.isHidden { policies.append(shortcut.hiddenWindows) }
            if w.isFullscreen { policies.append(shortcut.fullscreenWindows) }
            place(w, policies)
        }
        for app in apps.values where app.isRegular && !pidsWithWindows.contains(app.pid) {
            guard appAllowed(app), !hiddenByException(app, title: nil, windowless: true) else { continue }
            var policies = [shortcut.windowlessApps]
            if app.isHidden { policies.append(shortcut.hiddenWindows) }
            place(Window.windowless(app), policies)
        }

        let sorter = comparator(shortcut.orderBy)
        var result = primary.sorted(by: sorter) + atEnd.sorted(by: sorter)
        if shortcut.grouping == .onePerApp {
            var seen = Set<pid_t>()
            result = result.filter { seen.insert($0.app.pid).inserted }
        }
        return result
    }

    private func comparator(_ order: OrderBy) -> (Window, Window) -> Bool {
        func focus(_ w: Window) -> Int { w.isWindowless ? w.app.lastFocusOrder : w.lastFocusOrder }
        switch order {
        case .recentlyFocused:
            return { focus($0) != focus($1) ? focus($0) > focus($1) : $0.windowId > $1.windowId }
        case .recentlyCreated:
            return { $0.creationOrder != $1.creationOrder ? $0.creationOrder > $1.creationOrder : $0.windowId > $1.windowId }
        case .alphabeticalApp:
            return {
                let c = $0.app.name.localizedCaseInsensitiveCompare($1.app.name)
                if c != .orderedSame { return c == .orderedAscending }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .alphabeticalTitle:
            return {
                let c = $0.displayTitle(.windowTitle).localizedCaseInsensitiveCompare($1.displayTitle(.windowTitle))
                return c != .orderedSame ? c == .orderedAscending : focus($0) > focus($1)
            }
        case .spaceOrder:
            return {
                let a = $0.spaceIds.first.flatMap { Spaces.spaceIndex[$0] } ?? Int.max
                let b = $1.spaceIds.first.flatMap { Spaces.spaceIndex[$0] } ?? Int.max
                return a != b ? a < b : focus($0) > focus($1)
            }
        }
    }
}

/// Observes NSWorkspace.runningApplications to catch apps whose activation policy changes after launch.
final class KVOHelper: NSObject, Sendable {
    static let shared = KVOHelper()
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let inserted = change?[.newKey] as? [NSRunningApplication] ?? []
        Task { @MainActor in WindowManager.shared.runningAppsChanged(inserted: inserted) }
    }
}

/// Dock badge labels (e.g. unread counts), read from the Dock's accessibility tree.
@MainActor
enum Badges {
    private static let queue = DispatchQueue(label: "badges", qos: .utility)
    private static var lastRefresh: CFAbsoluteTime = 0

    /// Reads badges at most every few seconds (walking the Dock's AX tree costs dozens of IPCs).
    static func refresh(apps: [Application]) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastRefresh > 3 else { return }
        lastRefresh = now
        guard !Preferences.shared.s.hideAppBadges,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        queue.async {
            let axDock = AXUIElementCreateApplication(dock.processIdentifier)
            var labels: [String: String] = [:]
            let children: [AXUIElement] = axDock.attribute(kAXChildrenAttribute) ?? []
            for list in children where list.role == kAXListRole as String {
                let items: [AXUIElement] = list.attribute(kAXChildrenAttribute) ?? []
                for item in items {
                    guard let label: String = item.attribute("AXStatusLabel"), !label.isEmpty else { continue }
                    if let url: URL = item.attribute(kAXURLAttribute) {
                        labels[url.standardizedFileURL.path] = label
                    } else if let t = item.title {
                        labels["title:" + t] = label
                    }
                }
            }
            Task { @MainActor in
                for app in apps {
                    let path = app.runningApp.bundleURL?.standardizedFileURL.path ?? ""
                    app.badge = labels[path] ?? labels["title:" + app.name]
                }
            }
        }
    }
}
