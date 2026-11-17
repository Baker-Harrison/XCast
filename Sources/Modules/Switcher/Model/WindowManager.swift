import AppKit
import XCastKit
import ApplicationServices
import Synchronization

func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    let name = notification as String
    let pid = pid_t(Int(bitPattern: refcon))
    MainThread.fromMainRunLoop { WindowManager.shared.handle(notification: name, element: element, pid: pid) }
}

struct AXKey: Hashable, Sendable {
    let element: AXUIElement
    static func == (a: AXKey, b: AXKey) -> Bool { CFEqual(a.element, b.element) }
    func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
}

@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private(set) var apps: [pid_t: Application] = [:]
    private(set) var windows: [CGWindowID: Window] = [:]
    var byElement: [AXKey: CGWindowID] = [:]
    var prohibited: [pid_t: NSRunningApplication] = [:]
    private(set) var frontPid: pid_t?
    var nonWindows: [AXKey: CFAbsoluteTime] = [:]
    var pendingTitleReads = Set<CGWindowID>()
    var focusCounter = 1
    var creationCounter = 1
    let ownPid = ProcessInfo.processInfo.processIdentifier
    var onChange: (() -> Void)?
    var changeScheduled = false
    var started = false
    var observerTokens: [NSObjectProtocol] = []

    static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
    ]
    static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXTitleChangedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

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
        NSWorkspace.shared.addObserver(KVOHelper.shared, forKeyPath: "runningApplications", options: [.new], context: nil)

        for app in NSWorkspace.shared.runningApplications { addApp(app, initial: true) }
        frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        seedInitialOrder()
        if let front = NSWorkspace.shared.frontmostApplication { appActivated(front) }
    }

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

    func runningAppsChanged(inserted: [NSRunningApplication]) {
        guard started else { return }
        for app in inserted { addApp(app, initial: false) }
        for (pid, app) in prohibited where app.isTerminated || app.activationPolicy != .prohibited {
            prohibited.removeValue(forKey: pid)
            if !app.isTerminated { addApp(app, initial: false) }
        }
    }

    func addApp(_ running: NSRunningApplication, initial: Bool) {
        let pid = running.processIdentifier
        guard started, pid != ownPid, pid > 0, apps[pid] == nil else { return }
        guard running.activationPolicy != .prohibited else { prohibited[pid] = running; return }
        guard !Application.isXPCService(running) else { return }
        prohibited.removeValue(forKey: pid)
        let app = Application(running)
        apps[pid] = app
        observe(app)
        discoverWindows(app, bruteForce: initial)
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

    func removeApp(_ pid: pid_t) {
        prohibited.removeValue(forKey: pid)
        guard let app = apps.removeValue(forKey: pid) else { return }
        app.ax.run { $0.detachObserver() }
        for (wid, w) in windows where w.app === app { removeWindow(wid, reason: "app quit") }
        notifyChange()
    }

    func observe(_ app: Application) {
        let notifications = Self.appNotifications
        app.ax.run { $0.attachObserver(notifications: notifications) }
    }

    func discoverWindows(_ app: Application, bruteForce: Bool) {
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
    func register(_ s: WindowSnapshot, app: Application) -> Window {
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

    func removeWindow(_ wid: CGWindowID, reason: String = "") {
        guard let w = windows.removeValue(forKey: wid) else { return }
        if let el = w.axElement { byElement.removeValue(forKey: AXKey(element: el)) }
        if w.app.focusedWindowId == wid { w.app.focusedWindowId = nil; w.app.focusKnown = false }
        w.app.ax.forgetWindow(wid)
        ThumbnailService.shared.forget(wid)
    }

    func seedInitialOrder() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.started else { return }
            let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
            let zOrder = onScreen.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
            let sortedByCreation = self.windows.values.sorted { $0.windowId < $1.windowId }
            for (i, w) in sortedByCreation.enumerated() { w.creationOrder = i + 1 }
            self.creationCounter = sortedByCreation.count + 1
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
            guard let wid = byElement[AXKey(element: element)], pendingTitleReads.insert(wid).inserted else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                self.pendingTitleReads.remove(wid)
                app.ax.run { [weak self] _ in
                    guard let title = element.title else { return }
                    Task { @MainActor in
                        guard let self, let w = self.windows[wid], w.title != title else { return }
                        w.title = title
                        self.notifyChange()
                    }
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

    func resolve(_ element: AXUIElement, app: Application, done: @escaping @MainActor @Sendable (Window?) -> Void) {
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

    func isKnownNonWindow(_ key: AXKey) -> Bool {
        guard let t = nonWindows[key] else { return false }
        return CFAbsoluteTimeGetCurrent() - t < 3
    }

    func focusChanged(_ app: Application, to w: Window?) {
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

    func appActivated(_ running: NSRunningApplication) {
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

    func bumpFocus(_ w: Window) {
        w.lastFocusOrder = focusCounter
        w.app.lastFocusOrder = focusCounter
        focusCounter += 1
    }

    func markFocused(_ w: Window) {
        if w.isWindowless { w.app.lastFocusOrder = focusCounter; focusCounter += 1 } else { bumpFocus(w) }
    }

    func notifyChange() {
        guard !changeScheduled else { return }
        changeScheduled = true
        Task { [weak self] in
            self?.changeScheduled = false
            self?.onChange?()
        }
    }

}

final class KVOHelper: NSObject, Sendable {
    static let shared = KVOHelper()
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let inserted = change?[.newKey] as? [NSRunningApplication] ?? []
        Task { @MainActor in WindowManager.shared.runningAppsChanged(inserted: inserted) }
    }
}
