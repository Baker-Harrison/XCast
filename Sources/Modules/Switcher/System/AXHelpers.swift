import AppKit
import ApplicationServices

extension AXUIElement {
    func attribute<T>(_ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success, let v = value else { return nil }
        return v as? T
    }

    func axValue<T>(_ name: String, type: AXValueType, default d: T) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success, let v = value,
              CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var out = d
        let ok = withUnsafeMutableBytes(of: &out) { AXValueGetValue(v as! AXValue, type, $0.baseAddress!) }
        return ok ? out : nil
    }

    var title: String? { attribute(kAXTitleAttribute) }
    var role: String? { attribute(kAXRoleAttribute) }
    var subrole: String? { attribute(kAXSubroleAttribute) }
    var isMinimized: Bool { attribute(kAXMinimizedAttribute) ?? false }
    var isFullscreen: Bool { attribute("AXFullScreen") ?? false }
    var position: CGPoint? { axValue(kAXPositionAttribute, type: .cgPoint, default: .zero) }
    var size: CGSize? { axValue(kAXSizeAttribute, type: .cgSize, default: .zero) }
    var windows: [AXUIElement] { attribute(kAXWindowsAttribute) ?? [] }
    var focusedWindow: AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, kAXFocusedWindowAttribute as CFString, &value) == .success, let v = value,
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    var windowId: CGWindowID? {
        var wid: CGWindowID = 0
        return _AXUIElementGetWindow(self, &wid) == .success && wid != 0 ? wid : nil
    }

    var pid: pid_t? {
        var p: pid_t = 0
        return AXUIElementGetPid(self, &p) == .success ? p : nil
    }

    func set(_ name: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(self, name as CFString, value)
    }

    func perform(_ action: String) {
        AXUIElementPerformAction(self, action as CFString)
    }

    func button(_ attr: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attr as CFString, &value) == .success, let v = value,
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// Heuristic used by window switchers to decide whether an AX window is a "real" window.
    func isActualWindow(app: NSRunningApplication) -> Bool {
        guard role == kAXWindowRole as String else { return false }
        let sub = subrole ?? ""
        let bundle = app.bundleIdentifier ?? ""
        if sub == kAXStandardWindowSubrole as String || sub == kAXDialogSubrole as String { return true }
        // Some apps (e.g. Steam, Firefox PiP, JetBrains IDEs, Electron) use odd subroles for real windows.
        if sub == kAXFloatingWindowSubrole as String && ["com.apple.Preview", "org.mozilla.firefox", "com.jetbrains"].contains(where: bundle.hasPrefix) { return true }
        if sub == kAXUnknownSubrole as String, let s = size, s.width > 100, s.height > 100,
           ["com.valvesoftware.steam", "com.jetbrains", "com.microsoft.VSCode", "org.libreoffice"].contains(where: bundle.hasPrefix) { return true }
        return false
    }
}

enum AX {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func promptForTrust() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    static func setGlobalTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }
}

