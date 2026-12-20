import AppKit
import Carbon.HIToolbox
import Combine
import XCastCore
import XCastKit

@MainActor
enum PasteService {
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func copy(_ text: String, transient: Bool = false) {
        let pb = NSPasteboard.general; pb.clearContents(); pb.setString(text, forType: .string)
        if transient { pb.setData(Data(), forType: transientType) }
    }

    static func copy(_ image: NSImage) { let pb = NSPasteboard.general; pb.clearContents(); pb.writeObjects([image]) }

    @discardableResult
    static func paste(_ image: NSImage, into app: NSRunningApplication?, context: ModuleContext) -> Bool {
        copy(image); return activateAndPaste(into: app, context: context)
    }

    @discardableResult
    static func paste(_ text: String, into app: NSRunningApplication?, context: ModuleContext,
                      cursorOffsetFromEnd: Int? = nil, restoreClipboard: Bool = false) -> Bool {
        let snapshot = restoreClipboard ? snapshotPasteboard() : nil
        copy(text, transient: restoreClipboard)
        return activateAndPaste(into: app, context: context) {
            if let offset = cursorOffsetFromEnd, offset > 0 { postKey(CGKeyCode(kVK_LeftArrow), flags: [], count: offset) }
            if let snapshot { MainThread.after(0.4) { restorePasteboard(snapshot) } }
        }
    }

    private static func activateAndPaste(into app: NSRunningApplication?, context: ModuleContext, afterPaste: (@MainActor () -> Void)? = nil) -> Bool {
        guard context.ensure(.accessibility, for: "XCast") else { return false }
        if let app, app != NSRunningApplication.current, !app.isActive { app.activate(options: []) }
        MainThread.after(0.12) { postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand); afterPaste?() }
        return true
    }

    private static func snapshotPasteboard() -> [[(NSPasteboard.PasteboardType, Data)]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in item.types.compactMap { t in item.data(forType: t).map { (t, $0) } } }
    }

    private static func restorePasteboard(_ items: [[(NSPasteboard.PasteboardType, Data)]]) {
        let pb = NSPasteboard.general; pb.clearContents()
        let restored = items.compactMap { entries -> NSPasteboardItem? in
            guard !entries.isEmpty else { return nil }
            let item = NSPasteboardItem(); entries.forEach { item.setData($0.1, forType: $0.0) }; return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
    }

    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags, count: Int = 1) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
                ev?.flags = flags; ev?.post(tap: .cghidEventTap)
            }
        }
    }
}

@MainActor
final class SnippetExpander {
    private let snippets: SnippetStore
    private let context: ModuleContext
    private var monitor: Any?
    private var buffer = KeywordBuffer(maxLength: 64)
    private var cancellables = Set<AnyCancellable>()

    init(snippets: SnippetStore, settings: AppSettings, context: ModuleContext) {
        self.snippets = snippets; self.context = context
        let hasKeywords = snippets.$snippets.map { $0.contains { !$0.keyword.isEmpty } }.removeDuplicates()
        settings.$snippetExpansionEnabled.removeDuplicates().combineLatest(hasKeywords).map { $0 && $1 }.removeDuplicates()
            .sink { [weak self] in self?.setEnabled($0) }.store(in: &cancellables)
    }

    isolated deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    private func setEnabled(_ enabled: Bool) {
        if enabled {
            if monitor == nil { monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] in self?.handle($0) } }
        } else if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil; buffer.reset() }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags.contains(.command) || flags.contains(.control) { buffer.reset(); return }
        switch Int(event.keyCode) {
        case kVK_Delete: buffer.deleteBackward(); return
        case kVK_Return, kVK_Tab, kVK_Escape, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_ANSI_KeypadEnter: buffer.reset(); return
        default: break
        }
        guard let chars = event.characters, !chars.isEmpty,
              let keyword = buffer.append(chars, keywords: snippets.keywords),
              let snippet = snippets.snippet(forKeyword: keyword) else { return }
        let expanded = PlaceholderExpander.expand(snippet.text, context: PlaceholderContext(clipboard: NSPasteboard.general.string(forType: .string)))
        let ctx = context
        MainThread.after(0.05) {
            PasteService.postKey(CGKeyCode(kVK_Delete), flags: [], count: keyword.count)
            PasteService.paste(expanded.text, into: nil, context: ctx, cursorOffsetFromEnd: expanded.cursorOffsetFromEnd, restoreClipboard: true)
        }
    }
}
