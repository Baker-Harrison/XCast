import AppKit
import XCastKit
import Carbon.HIToolbox

@MainActor
enum PasteService {
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func copy(_ text: String, transient: Bool = false) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if transient { pasteboard.setData(Data(), forType: transientType) }
    }

    static func copy(_ image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @discardableResult
    static func paste(_ image: NSImage, into app: NSRunningApplication?, context: ModuleContext) -> Bool {
        copy(image)
        return activateAndPaste(into: app, context: context)
    }

    @discardableResult
    static func paste(_ text: String,
                      into app: NSRunningApplication?,
                      context: ModuleContext,
                      cursorOffsetFromEnd: Int? = nil,
                      restoreClipboard: Bool = false) -> Bool {
        let snapshot = restoreClipboard ? snapshotPasteboard() : nil
        copy(text, transient: restoreClipboard)
        return activateAndPaste(into: app, context: context) {
            if let offset = cursorOffsetFromEnd, offset > 0 {
                PasteService.postKey(CGKeyCode(kVK_LeftArrow), flags: [], count: offset)
            }
            if let snapshot {
                MainThread.after(0.4) { PasteService.restorePasteboard(snapshot) }
            }
        }
    }

    private static func activateAndPaste(into app: NSRunningApplication?,
                                         context: ModuleContext,
                                         afterPaste: (@MainActor () -> Void)? = nil) -> Bool {
        guard context.ensure(.accessibility, for: "XCast") else { return false }
        if let app, app != NSRunningApplication.current, !app.isActive {
            app.activate(options: [])
        }
        MainThread.after(0.12) {
            PasteService.postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            afterPaste?()
        }
        return true
    }

    private static func snapshotPasteboard() -> [[(NSPasteboard.PasteboardType, Data)]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restorePasteboard(_ items: [[(NSPasteboard.PasteboardType, Data)]]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let restored: [NSPasteboardItem] = items.compactMap { entries in
            guard !entries.isEmpty else { return nil }
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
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
