import AppKit
import ApplicationServices
import XCastKit

@MainActor
final class Application {
    let runningApp: NSRunningApplication
    let pid: pid_t
    let axApp: AXUIElement
    let name: String
    let bundleId: String?
    let ax: AppAXChannel
    let spaces: SpaceMap
    var lastFocusOrder = 0
    var badge: String?
    var focusedWindowId: CGWindowID?
    var focusKnown = false
    var lastAXRefresh: CFAbsoluteTime = 0
    var isHidden: Bool
    var isRegular: Bool
    lazy var icon: NSImage = runningApp.icon ?? NSWorkspace.shared.icon(for: .application)
    var iconCache: [Int: CGImage] = [:]

    init(_ app: NSRunningApplication, spaces: SpaceMap, callbacks: AXCallbackTarget) {
        self.spaces = spaces; runningApp = app; pid = app.processIdentifier
        axApp = AXUIElementCreateApplication(pid); bundleId = app.bundleIdentifier
        name = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        isHidden = app.isHidden; isRegular = app.activationPolicy == .regular
        ax = AppAXChannel(pid: pid, element: axApp, callbacks: callbacks)
    }

    static func isXPCService(_ app: NSRunningApplication) -> Bool {
        if app.bundleIdentifier?.hasPrefix("com.apple.WebKit.") == true { return true }
        return [app.bundleURL, app.executableURL].compactMap(\.?.path).contains { $0.hasSuffix(".xpc") || $0.contains(".xpc/") }
    }
}

@MainActor
final class Window: Identifiable {
    let windowId: CGWindowID
    let axElement: AXUIElement?
    let app: Application

    var title = ""
    var isMinimized = false, isFullscreen = false, isTabbed = false
    var frame: CGRect = .zero
    var spaceIds: [CGSSpaceID] = []
    var layer = 0, lastFocusOrder = 0, creationOrder = 0
    var thumbnail: CGImage?
    var thumbnailDate: Date?
    var thumbnailMaxHeight: CGFloat = 0

    nonisolated var id: String { windowId == 0 ? "app-\(app.pid)" : "win-\(windowId)" }
    var isWindowless: Bool { windowId == 0 }
    var isOnAllSpaces: Bool { spaceIds.count > 1 }
    var spaceNumber: Int? { (!isOnAllSpaces ? spaceIds.first : nil).flatMap { app.spaces.spaceIndex[$0] } }
    var isOnVisibleSpace: Bool { isOnAllSpaces || spaceIds.contains(where: app.spaces.visibleSpaceIds.contains) }

    init(windowId: CGWindowID, axElement: AXUIElement?, app: Application) {
        self.windowId = windowId; self.axElement = axElement; self.app = app
    }

    static func windowless(_ app: Application) -> Window {
        let w = Window(windowId: 0, axElement: nil, app: app)
        w.lastFocusOrder = app.lastFocusOrder
        return w
    }

    var renderHash: Int {
        var h = Hasher()
        h.combine(windowId); h.combine(app.pid); h.combine(title); h.combine(isMinimized); h.combine(isFullscreen)
        h.combine(app.isHidden); h.combine(spaceIds); h.combine(app.badge); h.combine(frame.width); h.combine(frame.height)
        return h.finalize()
    }

    func displayTitle(_ content: TitleContent) -> String {
        if isWindowless { return app.name }
        switch content {
        case .windowTitle: return title.isEmpty ? app.name : title
        case .appName: return app.name
        case .appNameAndWindowTitle: return title.isEmpty || title == app.name ? app.name : "\(app.name) - \(title)"
        }
    }

    func focus() {
        if app.isHidden { app.runningApp.unhide() }
        guard let ax = axElement, !isWindowless else {
            if let url = app.runningApp.bundleURL {
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            } else { app.runningApp.activate() }
            return
        }
        let wid = windowId, pid = app.pid, running = app.runningApp, wasMinimized = isMinimized
        DispatchQueue.global(qos: .userInteractive).async {
            if wasMinimized { ax.set(kAXMinimizedAttribute, kCFBooleanFalse) }
            if !PrivateAPI.focus(pid: pid, windowId: wid) { Task { @MainActor in running.activate() } }
            ax.perform(kAXRaiseAction)
        }
    }

    func close() {
        guard let ax = axElement else { quitApp(); return }
        let fullscreen = isFullscreen
        DispatchQueue.global(qos: .userInteractive).async {
            if fullscreen { ax.set("AXFullScreen", kCFBooleanFalse) }
            ax.button(kAXCloseButtonAttribute)?.perform(kAXPressAction)
        }
    }

    func toggleMinimize() {
        guard let ax = axElement else { return }
        let target = !isMinimized, fullscreen = isFullscreen
        isMinimized = target
        DispatchQueue.global(qos: .userInteractive).async {
            if target && fullscreen { ax.set("AXFullScreen", kCFBooleanFalse); Thread.sleep(forTimeInterval: 0.8) }
            ax.set(kAXMinimizedAttribute, target ? kCFBooleanTrue : kCFBooleanFalse)
        }
    }

    func toggleFullscreen() {
        guard let ax = axElement else { return }
        let target = !isFullscreen, minimized = isMinimized
        DispatchQueue.global(qos: .userInteractive).async {
            if minimized { ax.set(kAXMinimizedAttribute, kCFBooleanFalse) }
            ax.set("AXFullScreen", target ? kCFBooleanTrue : kCFBooleanFalse)
        }
    }

    func toggleHideApp() { if app.isHidden { app.runningApp.unhide() } else { app.runningApp.hide() } }
    func quitApp() { if app.bundleId != "com.apple.finder" { app.runningApp.terminate() } }
}
