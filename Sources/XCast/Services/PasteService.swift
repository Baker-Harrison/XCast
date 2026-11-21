import AppKit
import XCastKit
import Carbon.HIToolbox

@MainActor
enum PasteService {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static func copy(_ image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @discardableResult
    static func paste(_ image: NSImage, into app: NSRunningApplication?, context: ModuleContext) -> Bool {
        copy(image)
        guard context.ensure(.accessibility, for: "XCast") else { return false }
        if let app, app != NSRunningApplication.current, !app.isActive {
            app.activate(options: [])
        }
        MainThread.after(0.12) { PasteService.postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand) }
        return true
    }

    @discardableResult
    static func paste(_ text: String,
                      into app: NSRunningApplication?,
                      context: ModuleContext,
                      cursorOffsetFromEnd: Int? = nil,
                      restoreClipboard: Bool = false) -> Bool {
        let pasteboard = NSPasteboard.general
        let previous = restoreClipboard ? pasteboard.string(forType: .string) : nil
        copy(text)

        guard context.ensure(.accessibility, for: "XCast") else { return false }

        if let app, app != NSRunningApplication.current, !app.isActive {
            app.activate(options: [])
        }

        MainThread.after(0.12) {
            PasteService.postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            if let offset = cursorOffsetFromEnd, offset > 0 {
                PasteService.postKey(CGKeyCode(kVK_LeftArrow), flags: [], count: offset)
            }
            if let previous {
                MainThread.after(0.4) { PasteService.copy(previous) }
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
