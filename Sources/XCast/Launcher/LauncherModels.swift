import AppKit
import SwiftUI
import XCastKit

enum ItemIcon: Equatable { case file(String), symbol(String, Color), text(String), preview(String) }

typealias KeyShortcut = ModuleShortcut

extension ModuleShortcut {
    static func commandShift(_ key: String) -> ModuleShortcut { ModuleShortcut(key, [.command, .shift]) }
    static func control(_ key: String) -> ModuleShortcut { ModuleShortcut(key, .control) }
    static func controlShift(_ key: String) -> ModuleShortcut { ModuleShortcut(key, [.control, .shift]) }
    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
}

struct ItemAction: Identifiable {
    let id = UUID()
    var title: String
    var symbol: String
    var shortcut: KeyShortcut?
    var isDestructive = false
    var showsOnHover = false
    var handler: (LauncherViewModel) -> Void

    init(_ title: String, symbol: String, shortcut: KeyShortcut? = nil, isDestructive: Bool = false,
         showsOnHover: Bool = false, handler: @escaping (LauncherViewModel) -> Void) {
        self.title = title; self.symbol = symbol; self.shortcut = shortcut
        self.isDestructive = isDestructive; self.showsOnHover = showsOnHover; self.handler = handler
    }
}

struct ItemDetail {
    var text: String
    var isMonospaced = false
    var metadata: [(label: String, value: String)] = []
    var previewPath: String?
    var view: AnyView?
}

enum ItemStyle: Equatable {
    case standard
    case calculation(expression: String, expressionCaption: String, resultCaption: String)
    case metric(value: String, caption: String, symbol: String, color: Color)
    case card(id: String, height: CGFloat, view: @MainActor (Bool) -> AnyView)

    static func == (lhs: ItemStyle, rhs: ItemStyle) -> Bool {
        switch (lhs, rhs) {
        case (.standard, .standard): true
        case let (.calculation(a, b, c), .calculation(d, e, f)): a == d && b == e && c == f
        case let (.metric(a, b, c, d), .metric(e, f, g, h)): a == e && b == f && c == g && d == h
        case let (.card(a, b, _), .card(c, d, _)): a == c && b == d
        default: false
        }
    }
}

struct ResultItem: Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var icon: ItemIcon
    var accessory: String?
    var keywords: [String] = []
    var detail: ItemDetail?
    var style: ItemStyle = .standard
    var actions: [ItemAction]
    var badge: String?
    var section: String?
    var filePath: String?

    init(id: String, title: String, subtitle: String? = nil, icon: ItemIcon, accessory: String? = nil,
         keywords: [String] = [], detail: ItemDetail? = nil, actions: [ItemAction]) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.icon = icon
        self.accessory = accessory; self.keywords = keywords; self.detail = detail; self.actions = actions
    }
}

enum ResultLayout: Equatable { case list, grid(columns: Int) }
struct ResultSection: Identifiable { let id: String; var title: String?; var items: [ResultItem] }
struct Toast: Equatable { enum Style { case success, failure, info }; var id = UUID(); var message: String; var style: Style }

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
    let title: String; let searchPlaceholder: String; var onUpdate: (() -> Void)?
    private let icon: ItemIcon; private let actionTitle: String; private let allowsEmpty: Bool
    private let submit: (String, LauncherViewModel) -> Void

    init(title: String, placeholder: String, icon: ItemIcon, actionTitle: String, allowsEmpty: Bool = false,
         submit: @escaping (String, LauncherViewModel) -> Void) {
        self.title = title; self.searchPlaceholder = placeholder; self.icon = icon
        self.actionTitle = actionTitle; self.allowsEmpty = allowsEmpty; self.submit = submit
    }

    func sections(for query: String) -> [ResultSection] {
        let value = query.trimmingCharacters(in: .whitespaces)
        guard allowsEmpty || !value.isEmpty else {
            return [ResultSection(id: "hint", title: nil, items: [ResultItem(id: "argument-hint", title: "Type \(searchPlaceholder.lowercased())…", subtitle: title, icon: icon, actions: [])])]
        }
        let submit = self.submit
        return [ResultSection(id: "argument", title: nil, items: [
            ResultItem(id: "argument-submit", title: value.isEmpty ? actionTitle : "\(actionTitle) “\(value)”", subtitle: title, icon: icon,
                       actions: [ItemAction(actionTitle, symbol: "return") { submit(value, $0) }])
        ])]
    }
}

final class ConfirmScreen: LauncherScreen {
    let title: String; var searchPlaceholder: String { "Press ↵ to confirm, Esc to cancel" }; var onUpdate: (() -> Void)?
    private let message, confirmTitle: String; private let icon: ItemIcon; private let onConfirm: (LauncherViewModel) -> Void

    init(title: String, message: String, confirmTitle: String, icon: ItemIcon, onConfirm: @escaping (LauncherViewModel) -> Void) {
        self.title = title; self.message = message; self.confirmTitle = confirmTitle; self.icon = icon; self.onConfirm = onConfirm
    }

    func sections(for query: String) -> [ResultSection] {
        let onConfirm = self.onConfirm
        return [ResultSection(id: "confirm", title: message, items: [
            ResultItem(id: "confirm-yes", title: confirmTitle, icon: icon, actions: [ItemAction(confirmTitle, symbol: "checkmark", isDestructive: true) { onConfirm($0) }]),
            ResultItem(id: "confirm-no", title: "Cancel", icon: .symbol("xmark", .gray), actions: [ItemAction("Cancel", symbol: "xmark") { $0.pop() }])
        ])]
    }
}

final class TextOutputScreen: LauncherScreen {
    let title: String; var searchPlaceholder: String { title }; var onUpdate: (() -> Void)?
    private(set) var text: String; private(set) var loading: Bool
    var fullText: String? { loading && text.isEmpty ? "Running…" : text }; var isLoading: Bool { loading }

    init(title: String, text: String = "", loading: Bool = false) { self.title = title; self.text = text; self.loading = loading }
    func finish(with text: String) { self.text = text.isEmpty ? "(no output)" : text; loading = false; onUpdate?() }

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
