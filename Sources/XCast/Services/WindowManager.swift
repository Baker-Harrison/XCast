import AppKit
import ApplicationServices
import XCastCore

/// Moves and resizes the focused window of another app via the Accessibility API.
@MainActor
enum WindowManager {

    enum Failure: Error {
        case noPermission
        case noWindow
        case cannotMove
    }

    static func apply(_ position: WindowPosition, to app: NSRunningApplication?) -> Result<Void, Failure> {
        withFocusedWindow(of: app) { window, frame in
            guard let screen = screen(containing: frame) else { return .failure(.noWindow) }
            let target = position.frame(in: visibleFrameAX(of: screen), current: frame)
            return setFrame(target, of: window) ? .success(()) : .failure(.cannotMove)
        }
    }

    static func moveToNextDisplay(_ app: NSRunningApplication?) -> Result<Void, Failure> {
        withFocusedWindow(of: app) { window, frame in
            let screens = NSScreen.screens
            guard screens.count > 1, let current = screen(containing: frame),
                  let index = screens.firstIndex(of: current) else { return .failure(.cannotMove) }
            let next = screens[(index + 1) % screens.count]
            let target = WindowPosition.move(frame, from: visibleFrameAX(of: current), to: visibleFrameAX(of: next))
            return setFrame(target, of: window) ? .success(()) : .failure(.cannotMove)
        }
    }

    // MARK: - Accessibility plumbing

    private static func withFocusedWindow(of app: NSRunningApplication?,
                                          _ body: (AXUIElement, CGRect) -> Result<Void, Failure>) -> Result<Void, Failure> {
        guard Permissions.isAccessibilityTrusted else {
            Permissions.requestAccessibility()
            return .failure(.noPermission)
        }
        guard let app = app ?? NSWorkspace.shared.frontmostApplication,
              let window = focusedWindow(pid: app.processIdentifier),
              let windowFrame = currentFrame(of: window) else { return .failure(.noWindow) }
        return body(window, windowFrame)
    }

    private static func focusedWindow(pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value)
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            // Fall back to the first window.
            var windows: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windows) == .success,
                  let list = windows as? [AXUIElement], let first = list.first else { return nil }
            return first
        }
        return (value as! AXUIElement)
    }

    private static func currentFrame(of window: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func setFrame(_ frame: CGRect, of window: AXUIElement) -> Bool {
        var point = frame.origin
        var size = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &point),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return false }
        // Position → size → position: some apps clamp the size based on the old position.
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        let sized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        return sized == .success || moved == .success
    }

    // MARK: - Coordinate conversion

    /// Height of the primary screen; AX coordinates are flipped relative to it.
    private static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    private static func toAX(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func visibleFrameAX(of screen: NSScreen) -> CGRect {
        toAX(screen.visibleFrame)
    }

    private static func screen(containing axFrame: CGRect) -> NSScreen? {
        var best: NSScreen?
        var bestArea: CGFloat = -1
        for screen in NSScreen.screens {
            let intersection = toAX(screen.frame).intersection(axFrame)
            let area = intersection.isNull ? 0 : intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                best = screen
            }
        }
        return best ?? NSScreen.main
    }
}
