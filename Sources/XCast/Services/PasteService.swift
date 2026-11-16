import AppKit
import Carbon.HIToolbox

/// Copies text and pastes it into the frontmost app by synthesizing ⌘V.
@MainActor
enum PasteService {

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Pastes `text` into `app` (or whatever is frontmost).
    /// - Returns: `false` when Accessibility access is missing and the text was only copied.
    @discardableResult
    static func paste(_ text: String,
                      into app: NSRunningApplication?,
                      cursorOffsetFromEnd: Int? = nil,
                      restoreClipboard: Bool = false) -> Bool {
        let pasteboard = NSPasteboard.general
        let previous = restoreClipboard ? pasteboard.string(forType: .string) : nil
        copy(text)

        guard Permissions.isAccessibilityTrusted else {
            Permissions.requestAccessibility()
            return false
        }

        if let app, app != NSRunningApplication.current, !app.isActive {
            app.activate(options: [])
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            PasteService.postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            if let offset = cursorOffsetFromEnd, offset > 0 {
                PasteService.postKey(CGKeyCode(kVK_LeftArrow), flags: [], count: offset)
            }
            if let previous {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { PasteService.copy(previous) }
            }
        }
        return true
    }

    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags, count: Int = 1) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
            down?.flags = flags
            down?.post(tap: .cghidEventTap)
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
            up?.flags = flags
            up?.post(tap: .cghidEventTap)
        }
    }
}
