import AppKit
import SwiftUI
import XCastKit

@MainActor
protocol LauncherScreen: AnyObject {
    var title: String { get }
    var searchPlaceholder: String { get }
    var showsDetailPane: Bool { get }
    var layout: ResultLayout { get }
    var fullText: String? { get }
    var isLoading: Bool { get }
    var hostedEditor: HostedEditor? { get }
    var moduleWorkspace: ModuleWorkspace? { get }
    var workspaceView: AnyView? { get }
    var moduleID: String? { get }
    var closesLauncherOnExit: Bool { get }
    var initialSelectionID: String? { get }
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
    var moduleWorkspace: ModuleWorkspace? { nil }
    var workspaceView: AnyView? { nil }
    var moduleID: String? { nil }
    var closesLauncherOnExit: Bool { false }
    var initialSelectionID: String? { nil }
    func didAppear() {}
    func didDisappear() {}
}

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
                ResultItem(id: "argument-hint", title: "Type \(searchPlaceholder.lowercased())…", subtitle: title, icon: icon, actions: [])
            ])]
        }
        let submit = self.submit
        return [ResultSection(id: "argument", title: nil, items: [
            ResultItem(id: "argument-submit", title: value.isEmpty ? actionTitle : "\(actionTitle) “\(value)”",
                       subtitle: title, icon: icon, actions: [ItemAction(actionTitle, symbol: "return") { submit(value, $0) }])
        ])]
    }
}

final class ConfirmScreen: LauncherScreen {
    let title: String
    var searchPlaceholder: String { "Press ↵ to confirm, Esc to cancel" }
    var onUpdate: (() -> Void)?
    private let message, confirmTitle: String
    private let icon: ItemIcon
    private let onConfirm: (LauncherViewModel) -> Void

    init(title: String, message: String, confirmTitle: String, icon: ItemIcon, onConfirm: @escaping (LauncherViewModel) -> Void) {
        self.title = title; self.message = message; self.confirmTitle = confirmTitle; self.icon = icon; self.onConfirm = onConfirm
    }

    func sections(for query: String) -> [ResultSection] {
        let onConfirm = self.onConfirm
        return [ResultSection(id: "confirm", title: message, items: [
            ResultItem(id: "confirm-yes", title: confirmTitle, icon: icon,
                       actions: [ItemAction(confirmTitle, symbol: "checkmark", isDestructive: true) { onConfirm($0) }]),
            ResultItem(id: "confirm-no", title: "Cancel", icon: .symbol("xmark", .gray),
                       actions: [ItemAction("Cancel", symbol: "xmark") { $0.pop() }])
        ])]
    }
}

final class TextOutputScreen: LauncherScreen {
    let title: String
    var searchPlaceholder: String { title }
    var onUpdate: (() -> Void)?
    private(set) var text: String
    private(set) var loading: Bool
    var fullText: String? { loading && text.isEmpty ? "Running…" : text }
    var isLoading: Bool { loading }

    init(title: String, text: String = "", loading: Bool = false) {
        self.title = title; self.text = text; self.loading = loading
    }

    func finish(with text: String) {
        self.text = text.isEmpty ? "(no output)" : text; loading = false; onUpdate?()
    }

    func sections(for query: String) -> [ResultSection] {
        let text = self.text
        return [ResultSection(id: "output", title: nil, items: [
            ResultItem(id: "output", title: title, icon: .symbol("terminal", .gray), actions: [
                ItemAction("Copy Output", symbol: "doc.on.doc") { $0.copy(text) },
                ItemAction("Paste Output", symbol: "doc.on.clipboard") { $0.paste(text) }
            ])
        ])]
    }
}

final class EditorScreen: LauncherScreen {
    let editor: HostedEditor; let closesLauncherOnExit: Bool; var onUpdate: (() -> Void)?
    var title: String { editor.title }; var searchPlaceholder: String { editor.title }; var hostedEditor: HostedEditor? { editor }
    init(editor: HostedEditor, closesLauncherOnExit: Bool) { self.editor = editor; self.closesLauncherOnExit = closesLauncherOnExit }
    func sections(for query: String) -> [ResultSection] { [] }
    func didDisappear() { editor.close() }
}

final class WorkspaceScreen: LauncherScreen {
    let workspace: ModuleWorkspace; let moduleID: String?; let cachedView: AnyView; var onUpdate: (() -> Void)?
    var title: String { workspace.title }; var searchPlaceholder: String { workspace.title }
    var moduleWorkspace: ModuleWorkspace? { workspace }; var workspaceView: AnyView? { cachedView }
    init(workspace: ModuleWorkspace, moduleID: String?) { self.workspace = workspace; self.moduleID = moduleID; self.cachedView = workspace.makeView() }
    func didAppear() { workspace.onAppear?() }
    func didDisappear() { workspace.onDisappear?() }
    func sections(for query: String) -> [ResultSection] { [] }
}
