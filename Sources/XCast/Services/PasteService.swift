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
        guard let target = prepare(app, context) else { return false }
        copy(image)
        schedulePaste(target, context: context)
        return true
    }

    @discardableResult
    static func paste(_ text: String, into app: NSRunningApplication?, context: ModuleContext,
                      cursorOffsetFromEnd: Int? = nil, restoreClipboard: Bool = false) -> Bool {
        guard let target = prepare(app, context) else { return false }
        let snapshot = restoreClipboard ? snapshotPasteboard() : nil
        copy(text, transient: restoreClipboard)
        schedulePaste(target, context: context, offset: cursorOffsetFromEnd) {
            if let snapshot { restorePasteboard(snapshot) }
        }
        return true
    }

    private static func prepare(_ app: NSRunningApplication?, _ context: ModuleContext) -> NSRunningApplication? {
        guard let app, !app.isTerminated, app != .current, context.ensure(.accessibility, for: "XCast"),
              app.isActive || app.activate(options: []) else { return nil }
        return app
    }

    private static func schedulePaste(_ target: NSRunningApplication, context: ModuleContext, offset: Int? = nil,
                                      restore: (@MainActor () -> Void)? = nil) {
        let change = NSPasteboard.general.changeCount
        MainThread.after(0.12) {
            guard NSPasteboard.general.changeCount == change else { return }
            guard target.isActive, !target.isTerminated, context.isGranted(.accessibility) else { restore?(); return }
            postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand, target: target)
            if let offset, offset > 0 { postKey(CGKeyCode(kVK_LeftArrow), flags: [], count: offset, target: target) }
            if let restore {
                MainThread.after(0.4) { if NSPasteboard.general.changeCount == change { restore() } }
            }
        }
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

    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags, count: Int = 1, target: NSRunningApplication) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
                ev?.flags = flags; ev?.postToPid(target.processIdentifier)
            }
        }
    }
}

@MainActor
final class SnippetExpander {
    private let snippets: SnippetStore
    private let context: ModuleContext
    private var monitor: Any?
    private var typingApp: pid_t?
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
        guard let target = NSWorkspace.shared.frontmostApplication else { buffer.reset(); return }
        if target.processIdentifier != typingApp { buffer.reset(); typingApp = target.processIdentifier }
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
        MainThread.after(0.05) { [weak self] in
            guard self?.monitor != nil, target.isActive, !target.isTerminated, ctx.isGranted(.accessibility) else { return }
            PasteService.postKey(CGKeyCode(kVK_Delete), flags: [], count: keyword.count, target: target)
            PasteService.paste(expanded.text, into: target, context: ctx, cursorOffsetFromEnd: expanded.cursorOffsetFromEnd, restoreClipboard: true)
        }
    }
}
