import AppKit
import SwiftUI
import XCastKit

/// A page in the launcher's navigation stack. The root search is one; Clipboard
/// History, Snippets, Emoji, File Search etc. are pushed on top of it.
@MainActor
protocol LauncherScreen: AnyObject {
    var title: String { get }
    var searchPlaceholder: String { get }
    /// Show a detail pane on the right for the selected item.
    var showsDetailPane: Bool { get }
    /// A list of rows, or a grid of previews.
    var layout: ResultLayout { get }
    /// Text shown instead of a list (script output, etc.).
    var fullText: String? { get }
    /// Shows a spinner in the search bar.
    var isLoading: Bool { get }
    var hostedEditor: HostedEditor? { get }
    var closesLauncherOnExit: Bool { get }
    var initialSelectionID: String? { get }
    /// Called by async screens when their content changes.
    var onUpdate: (() -> Void)? { get set }

    func sections(for query: String) -> [ResultSection]
    func didAppear()
    func didDisappear()
}

extension LauncherScreen {
    var showsDetailPane: Bool { false }
    var layout: ResultLayout { .list }
    var fullText: String? { nil }
    var isLoading: Bool { false }
    var hostedEditor: HostedEditor? { nil }
    var closesLauncherOnExit: Bool { false }
    var initialSelectionID: String? { nil }
    func didAppear() {}
    func didDisappear() {}
}

/// Asks for a single value (a query for a quick link, a script argument...).
final class ArgumentScreen: LauncherScreen {
    let title: String
    let searchPlaceholder: String
    var onUpdate: (() -> Void)?
    private let icon: ItemIcon
    private let actionTitle: String
    private let allowsEmpty: Bool
    private let submit: (String, LauncherViewModel) -> Void

    init(title: String, placeholder: String, icon: ItemIcon, actionTitle: String,
         allowsEmpty: Bool = false, submit: @escaping (String, LauncherViewModel) -> Void) {
        self.title = title
        self.searchPlaceholder = placeholder
        self.icon = icon
        self.actionTitle = actionTitle
        self.allowsEmpty = allowsEmpty
        self.submit = submit
    }

    func sections(for query: String) -> [ResultSection] {
        let value = query.trimmingCharacters(in: .whitespaces)
        guard allowsEmpty || !value.isEmpty else {
            return [ResultSection(id: "hint", title: nil, items: [
                ResultItem(id: "argument-hint", title: "Type \(searchPlaceholder.lowercased())…",
                           subtitle: title, icon: icon, actions: [])
            ])]
        }
        let submit = self.submit
        let item = ResultItem(
            id: "argument-submit",
            title: value.isEmpty ? actionTitle : "\(actionTitle) “\(value)”",
            subtitle: title,
            icon: icon,
            actions: [ItemAction(actionTitle, symbol: "return") { vm in submit(value, vm) }]
        )
        return [ResultSection(id: "argument", title: nil, items: [item])]
    }
}

/// "Are you sure?" for destructive commands.
final class ConfirmScreen: LauncherScreen {
    let title: String
    var searchPlaceholder: String { "Press ↵ to confirm, Esc to cancel" }
    var onUpdate: (() -> Void)?
    private let message: String
    private let confirmTitle: String
    private let icon: ItemIcon
    private let onConfirm: (LauncherViewModel) -> Void

    init(title: String, message: String, confirmTitle: String, icon: ItemIcon,
         onConfirm: @escaping (LauncherViewModel) -> Void) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.icon = icon
        self.onConfirm = onConfirm
    }

    func sections(for query: String) -> [ResultSection] {
        let onConfirm = self.onConfirm
        return [ResultSection(id: "confirm", title: message, items: [
            ResultItem(id: "confirm-yes", title: confirmTitle, icon: icon,
                       actions: [ItemAction(confirmTitle, symbol: "checkmark", isDestructive: true) { vm in onConfirm(vm) }]),
            ResultItem(id: "confirm-no", title: "Cancel", icon: .symbol("xmark", .gray),
                       actions: [ItemAction("Cancel", symbol: "xmark") { vm in vm.pop() }])
        ])]
    }
}

/// Shows text, e.g. the output of a script command.
final class TextOutputScreen: LauncherScreen {
    let title: String
    var searchPlaceholder: String { title }
    var onUpdate: (() -> Void)?
    private(set) var text: String
    private(set) var loading: Bool
    var fullText: String? { loading && text.isEmpty ? "Running…" : text }
    var isLoading: Bool { loading }

    init(title: String, text: String = "", loading: Bool = false) {
        self.title = title
        self.text = text
        self.loading = loading
    }

    func finish(with text: String) {
        self.text = text.isEmpty ? "(no output)" : text
        loading = false
        onUpdate?()
    }

    func sections(for query: String) -> [ResultSection] {
        let text = self.text
        return [ResultSection(id: "output", title: nil, items: [
            ResultItem(id: "output", title: title, icon: .symbol("terminal", .gray), actions: [
                ItemAction("Copy Output", symbol: "doc.on.doc") { vm in vm.copy(text) },
                ItemAction("Paste Output", symbol: "doc.on.clipboard") { vm in vm.paste(text) }
            ])
        ])]
    }
}
