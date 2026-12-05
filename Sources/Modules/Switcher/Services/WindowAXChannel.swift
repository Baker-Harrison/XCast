import AppKit
import ApplicationServices
import Synchronization
import XCastKit

@MainActor
final class AXCallbackTarget {
    let pid: pid_t
    weak var manager: WindowManager?
    let token: Int
    private static var nextToken = 1
    private static var active: [Int: AXCallbackTarget] = [:]

    init(pid: pid_t, manager: WindowManager) {
        self.pid = pid; self.manager = manager; token = Self.nextToken; Self.nextToken += 1
    }

    func register() { Self.active[token] = self }
    func unregister() { Self.active.removeValue(forKey: token) }

    static func dispatch(token: Int, name: String, element: AXUIElement) {
        if let target = active[token] { target.manager?.handle(notification: name, element: element, pid: target.pid) }
    }
}

func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    let token = Int(bitPattern: refcon), name = notification as String
    MainThread.fromMainRunLoop { AXCallbackTarget.dispatch(token: token, name: name, element: element) }
}

final class AppAXChannel: Sendable {
    let pid: pid_t, element: AXUIElement
    private let callbacks: AXCallbackTarget, token: Int, queue: DispatchQueue
    private let state = Mutex(ChannelState())

    private struct ChannelState {
        var observer: AXObserver?, detached = false, observedWindows = Set<CGWindowID>(), backoffUntil: CFAbsoluteTime = 0
    }

    private static let target = DispatchQueue(label: "ax.apps", qos: .userInitiated, attributes: .concurrent)

    @MainActor
    init(pid: pid_t, element: AXUIElement, callbacks: AXCallbackTarget) {
        self.pid = pid; self.element = element; self.callbacks = callbacks; token = callbacks.token
        queue = DispatchQueue(label: "ax.app.\(pid)", qos: .userInitiated, target: Self.target)
    }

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
        guard state.withLock({ $0.observer == nil && !$0.detached }) else { return }
        var observer: AXObserver?
        guard AXObserverCreate(pid, axCallback, &observer) == .success, let obs = observer else { return }
        let refcon = UnsafeMutableRawPointer(bitPattern: token)
        var ok = false
        for n in notifications where AXObserverAddNotification(obs, element, n as CFString, refcon) == .success { ok = true }
        guard ok, state.withLock({ s -> Bool in guard !s.detached, s.observer == nil else { return false }; s.observer = obs; return true }) else { return }
        let callbacks = self.callbacks
        MainThread.fromAnyThread {
            guard self.state.withLock({ !$0.detached }) else { return }
            callbacks.register()
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
    }

    func detachObserver() {
        let obs = state.withLock { s -> AXObserver? in s.detached = true; let o = s.observer; s.observer = nil; s.observedWindows.removeAll(); return o }
        let callbacks = self.callbacks
        MainThread.fromAnyThread {
            callbacks.unregister()
            if let obs { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode) }
        }
    }

    func observeWindow(_ window: AXUIElement, wid: CGWindowID, notifications: [String]) {
        guard let obs = state.withLock({ s -> AXObserver? in guard let o = s.observer, !s.detached, s.observedWindows.insert(wid).inserted else { return nil }; return o }) else { return }
        let refcon = UnsafeMutableRawPointer(bitPattern: token)
        for n in notifications { AXObserverAddNotification(obs, window, n as CFString, refcon) }
    }

    func forgetWindow(_ wid: CGWindowID) { state.withLock { _ = $0.observedWindows.remove(wid) } }
}

struct WindowSnapshot: Sendable {
    let element: AXUIElement, wid: CGWindowID, title: String, minimized: Bool, fullscreen: Bool, frame: CGRect
    init(_ el: AXUIElement, wid: CGWindowID) {
        element = el; self.wid = wid; title = el.title ?? ""; minimized = el.isMinimized
        fullscreen = el.isFullscreen; frame = CGRect(origin: el.position ?? .zero, size: el.size ?? .zero)
    }
}

@MainActor
final class DockBadges {
    private let queue = DispatchQueue(label: "badges", qos: .utility), prefs: SwitcherPreferences
    private var lastRefresh: CFAbsoluteTime = 0

    init(prefs: SwitcherPreferences) { self.prefs = prefs }

    func refresh(apps: [Application]) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastRefresh > 3, !prefs.value.hideAppBadges,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        lastRefresh = now
        queue.async {
            let axDock = AXUIElementCreateApplication(dock.processIdentifier)
            var labels: [String: String] = [:]
            for list in (axDock.attribute(kAXChildrenAttribute) as [AXUIElement]?) ?? [] where list.role == kAXListRole as String {
                for item in (list.attribute(kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
                    guard let label: String = item.attribute("AXStatusLabel"), !label.isEmpty else { continue }
                    if let url: URL = item.attribute(kAXURLAttribute) { labels[url.standardizedFileURL.path] = label }
                    else if let t = item.title { labels["title:" + t] = label }
                }
            }
            Task { @MainActor in
                for app in apps { app.badge = labels[app.runningApp.bundleURL?.standardizedFileURL.path ?? ""] ?? labels["title:" + app.name] }
            }
        }
    }
}
