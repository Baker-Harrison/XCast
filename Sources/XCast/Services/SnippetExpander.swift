import AppKit
import Carbon.HIToolbox
import Combine
import XCastCore

/// Watches typing system-wide and replaces snippet keywords with their text.
/// Requires Accessibility access.
final class SnippetExpander {
    private let snippets: SnippetStore
    private let settings: AppSettings
    private var monitor: Any?
    private var buffer = KeywordBuffer(maxLength: 64)
    private var cancellables = Set<AnyCancellable>()

    init(snippets: SnippetStore, settings: AppSettings) {
        self.snippets = snippets
        self.settings = settings
        settings.$snippetExpansionEnabled
            .removeDuplicates()
            .sink { [weak self] enabled in self?.setEnabled(enabled) }
            .store(in: &cancellables)
    }

    private func setEnabled(_ enabled: Bool) {
        if enabled {
            guard monitor == nil else { return }
            if !Permissions.isAccessibilityTrusted { Permissions.requestAccessibility() }
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event)
            }
        } else if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            buffer.reset()
        }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags.contains(.command) || flags.contains(.control) {
            buffer.reset()
            return
        }
        switch Int(event.keyCode) {
        case kVK_Delete:
            buffer.deleteBackward()
            return
        case kVK_Return, kVK_Tab, kVK_Escape, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_ANSI_KeypadEnter:
            buffer.reset()
            return
        default:
            break
        }
        guard let characters = event.characters, !characters.isEmpty else { return }
        if let keyword = buffer.append(characters, keywords: snippets.keywords),
           let snippet = snippets.snippet(forKeyword: keyword) {
            expand(snippet, keyword: keyword)
        }
    }

    private func expand(_ snippet: Snippet, keyword: String) {
        let context = PlaceholderContext(clipboard: NSPasteboard.general.string(forType: .string))
        let expanded = PlaceholderExpander.expand(snippet.text, context: context)
        // Give the target app a moment to receive the final keystroke first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            PasteService.postKey(CGKeyCode(kVK_Delete), flags: [], count: keyword.count)
            PasteService.paste(expanded.text, into: nil,
                               cursorOffsetFromEnd: expanded.cursorOffsetFromEnd,
                               restoreClipboard: true)
        }
    }
}
