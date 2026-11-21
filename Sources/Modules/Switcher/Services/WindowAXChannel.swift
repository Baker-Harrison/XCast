import AppKit
import XCastKit
import ApplicationServices
import Synchronization

@MainActor
final class AXCallbackTarget {
    let pid: pid_t
    weak var manager: WindowManager?

    init(pid: pid_t, manager: WindowManager) {
        self.pid = pid
        self.manager = manager
    }
}

func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    let targetBits = Int(bitPattern: refcon)
    let name = notification as String
    MainThread.fromMainRunLoop {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: targetBits) else { return }
        let target = Unmanaged<AXCallbackTarget>.fromOpaque(pointer).takeUnretainedValue()
        target.manager?.handle(notification: name, element: element, pid: target.pid)
    }
}

final class AppAXChannel: Sendable {
    let pid: pid_t
    let element: AXUIElement
    private let callbacks: AXCallbackTarget
    private let refconBits: Int
    private let queue: DispatchQueue
    private let state = Mutex(ChannelState())

    private struct ChannelState {
        var observer: AXObserver?
        var observedWindows = Set<CGWindowID>()
        var backoffUntil: CFAbsoluteTime = 0
    }

    private static let target = DispatchQueue(label: "ax.apps", qos: .userInitiated, attributes: .concurrent)

    init(pid: pid_t, element: AXUIElement, callbacks: AXCallbackTarget) {
        self.pid = pid
        self.element = element
        self.callbacks = callbacks
        refconBits = Int(bitPattern: Unmanaged.passUnretained(callbacks).toOpaque())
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
        let refcon = UnsafeMutableRawPointer(bitPattern: refconBits)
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
        let refcon = UnsafeMutableRawPointer(bitPattern: refconBits)
        for n in notifications { AXObserverAddNotification(obs, window, n as CFString, refcon) }
    }

    func forgetWindow(_ wid: CGWindowID) {
        state.withLock { _ = $0.observedWindows.remove(wid) }
    }
}

struct WindowSnapshot: Sendable {
    let element: AXUIElement
    let wid: CGWindowID
    let title: String
    let minimized: Bool
    let fullscreen: Bool
    let frame: CGRect

    init(_ el: AXUIElement, wid: CGWindowID) {
        element = el
        self.wid = wid
        title = el.title ?? ""
        minimized = el.isMinimized
        fullscreen = el.isFullscreen
        frame = CGRect(origin: el.position ?? .zero, size: el.size ?? .zero)
    }
}

@MainActor
final class DockBadges {
    private let queue = DispatchQueue(label: "badges", qos: .utility)
    private var lastRefresh: CFAbsoluteTime = 0
    private let prefs: SwitcherPreferences

    init(prefs: SwitcherPreferences) { self.prefs = prefs }

    func refresh(apps: [Application]) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastRefresh > 3 else { return }
        lastRefresh = now
        guard !prefs.value.hideAppBadges,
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
