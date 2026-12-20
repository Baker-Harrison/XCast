import AppKit
import AwakeKit
import CaptureKit
import Combine
import FocusKit
import MediaKit
import MonitorKit
import SwitcherKit
import PDFLibraryKit
import XCastCore
import XCastKit
import WindowsKit

@MainActor
final class ModuleRegistry: ObservableObject {
    let monitorInspector = WorkspaceInspector()
    let modules: [XCastModule]
    @Published private(set) var enabledIDs: Set<String>
    private let context: ModuleContext
    private var defaults: PreferenceStore { context.preferences }
    private var started = Set<String>()
    private var commandCache: [(id: String, name: String, items: [ResultItem])]?

    func invalidateCommands() { commandCache = nil }

    static func builtInModules(context: ModuleContext) -> [XCastModule] {
        [CaptureModule(context: context), WindowsModule(context: context), SwitcherModule(context: context),
         MonitorModule(context: context), FocusModule(context: context), AwakeModule(context: context),
         PDFLibraryModule(context: context), MediaModule(context: context)]
    }

    init(context: ModuleContext, modules: [XCastModule]? = nil) {
        self.context = context
        let resolved = modules ?? ModuleRegistry.builtInModules(context: context)
        self.modules = resolved
        enabledIDs = Set(resolved.map(\.id).filter {
            let key = Self.enabledKey($0)
            return context.preferences.object(forKey: key) == nil || context.preferences.bool(forKey: key)
        })
    }

    private static func enabledKey(_ id: String) -> String { "module.\(id).enabled" }
    var active: [XCastModule] { modules.filter { enabledIDs.contains($0.id) } }
    func module(withID id: String) -> XCastModule? { active.first { $0.id == id } }
    func isEnabled(_ module: XCastModule) -> Bool { enabledIDs.contains(module.id) }

    func setEnabled(_ module: XCastModule, _ enabled: Bool) {
        let id = module.id
        defaults.set(enabled, forKey: Self.enabledKey(id))
        commandCache = nil
        if enabled {
            enabledIDs.insert(id)
            if !started.contains(id) { module.start(); started.insert(id) }
        } else {
            if id == "monitor" { monitorInspector.close() }
            enabledIDs.remove(id)
            if started.contains(id) { module.stop(); started.remove(id) }
        }
    }

    func startEnabled(staggered: Bool = false) {
        let pending = modules.filter { enabledIDs.contains($0.id) && !started.contains($0.id) }
        if !staggered { pending.forEach(startIfNeeded); return }
        for module in pending { MainThread.next { [weak self] in self?.startIfNeeded(module) } }
    }

    private func startIfNeeded(_ module: XCastModule) {
        guard enabledIDs.contains(module.id), !started.contains(module.id) else { return }
        module.start(); started.insert(module.id)
    }

    func releaseMemory() { modules.forEach { $0.releaseMemory() } }
    func stopAll() { monitorInspector.close(); modules.filter { started.contains($0.id) }.forEach { $0.stop() }; started.removeAll() }

    func missingRequiredPermissions() -> [Permission] {
        var needed: [Permission] = [.accessibility]
        for p in active.flatMap(\.permissions) where p.required && !needed.contains(p.permission) { needed.append(p.permission) }
        return needed.filter { !context.isGranted($0) }
    }

    func commandSections() -> [(id: String, name: String, items: [ResultItem])] {
        if let commandCache { return commandCache }
        let sections = active.map { m in (id: m.id, name: m.name, items: m.commands().map { ModuleItems.item($0, module: m) }) }
            .filter { !$0.items.isEmpty }
        commandCache = sections
        return sections
    }

    func commandItems() -> [ResultItem] { commandSections().flatMap(\.items) }
    func livePills() -> [ModuleLivePill] { active.flatMap { $0.livePills() }.sorted { $0.priority > $1.priority } }
    func workspace(for moduleID: String) -> ModuleWorkspace? { module(withID: moduleID)?.workspace() }
    func menuItems() -> [NSMenuItem] { active.flatMap { $0.menuItems() } }

    func highlightSections() -> [(id: String, name: String, items: [ResultItem])] {
        active.compactMap { m in
            let items = m.launcherHighlights().map { ModuleItems.item($0, module: m, idPrefix: "highlight:\(m.id)") }
            return items.isEmpty ? nil : (id: m.id, name: m.name, items: items)
        }
    }

    func liveItems(for ids: Set<String>, query: String) -> [String: ResultItem] {
        var updated: [String: ResultItem] = [:]
        for module in active {
            let prefix = "module:\(module.id)"
            let commandIDs = Set(ids.filter { $0.hasPrefix(prefix + ":") })
            if !commandIDs.isEmpty {
                for command in module.results(for: query) where commandIDs.contains("\(prefix):\(command.id)") {
                    let item = ModuleItems.item(command, module: module)
                    updated[item.id] = item
                }
                if !commandIDs.allSatisfy({ updated[$0] != nil }) {
                    for command in module.commands() where commandIDs.contains("\(prefix):\(command.id)") {
                        let id = "\(prefix):\(command.id)"
                        if updated[id] == nil { updated[id] = ModuleItems.item(command, module: module) }
                    }
                }
            }
            let highlights = "highlight:\(module.id)"
            if ids.contains(where: { $0.hasPrefix(highlights + ":") }) {
                for command in module.launcherHighlights() where ids.contains("\(highlights):\(command.id)") {
                    let item = ModuleItems.item(command, module: module, idPrefix: highlights)
                    updated[item.id] = item
                }
            }
        }
        return updated
    }

    func fallbackItems(_ query: String) -> [ResultItem] {
        active.flatMap { m in m.fallbackResults(for: query).map { ModuleItems.item($0, module: m, idPrefix: "fallback:\(m.id)") } }
    }

    func queryItems(_ query: String) -> [ResultItem] {
        let wantsPlayback = ["now playing", "spotify", "music", "media", "player"].contains(query.lowercased())
        return active.filter { $0.id == "pdfs" || ($0.id == "media" && wantsPlayback) }
            .flatMap { module in module.results(for: query).map { ModuleItems.item($0, module: module) } }
    }
}

@MainActor
enum ModuleItems {
    static func detail(of command: ModuleCommand) -> ItemDetail? {
        switch command.detail {
        case .view(let build): return ItemDetail(text: "", view: build())
        case .text(let text): return ItemDetail(text: text, previewPath: command.icon.previewPath)
        case nil: return nil
        }
    }

    static func item(_ command: ModuleCommand, module: XCastModule, idPrefix: String? = nil) -> ResultItem {
        let icon: ItemIcon = switch command.icon.artwork {
        case .preview(let path): .preview(path)
        case .fileIcon(let path): .file(path)
        case nil: .symbol(command.icon.symbol, command.icon.color)
        }
        let sym = command.icon.symbol
        let action: ItemAction = switch command.action {
        case .run(let run):
            ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") {
                $0.close(); if let msg = run() { HUD.show(msg, symbol: sym) }
            }
        case .runInLauncher(let run):
            ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") { _ in
                if let msg = run() { HUD.show(msg, symbol: sym) }
            }
        case .list(let title, let placeholder, let provider):
            ItemAction("Open", symbol: "arrow.right") { $0.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, provider: provider)) }
        case .liveList(let title, let placeholder, let live, let provider):
            ItemAction(command.presentation.actionTitle ?? "Open", symbol: "arrow.right") {
                $0.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, live: live, provider: provider))
            }
        case .grid(let title, let placeholder, let columns, let provider):
            ItemAction("Open", symbol: "arrow.right") {
                $0.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, layout: .grid(columns: max(1, columns)), provider: provider))
            }
        }
        let extras = command.extraActions.map { extra in
            ItemAction(extra.title, symbol: extra.symbol,
                       shortcut: extra.shortcut.map { KeyShortcut(key: $0.key, modifiers: $0.modifiers) },
                       isDestructive: extra.isDestructive, showsOnHover: extra.showsOnHover) { vm in
                if extra.keepsLauncherOpen {
                    let msg = extra.run(); vm.refresh(); if let msg { vm.showToast(msg) }
                } else {
                    vm.close(); if let msg = extra.run() { HUD.show(msg, symbol: extra.symbol) }
                }
            }
        }
        var item = ResultItem(id: "\(idPrefix ?? "module:\(module.id)"):\(command.id)", title: command.title,
                              subtitle: command.subtitle, icon: icon, accessory: command.presentation.accessory ?? module.name,
                              keywords: command.keywords + [module.name], detail: Self.detail(of: command), actions: [action] + extras)
        switch command.presentation.style {
        case .row: break
        case .metric(let value, let caption): item.style = .metric(value: value, caption: caption, symbol: sym, color: command.icon.color)
        case .card(let id, let height, let view): item.style = .card(id: id, height: height, view: view)
        }
        item.badge = command.presentation.badge
        item.section = command.presentation.section
        item.filePath = command.icon.previewPath
        return item
    }
}

final class ModuleListScreen: LauncherScreen {
    let title: String
    let searchPlaceholder: String
    var onUpdate: (() -> Void)?
    private let module: XCastModule
    private let provider: @MainActor () -> [ModuleCommand]
    private var hasDetail = false
    private let live: ModuleLiveList?
    private var refreshTimer: Timer?
    let layout: ResultLayout
    var moduleID: String? { module.id }
    var showsDetailPane: Bool { layout == .list && hasDetail }
    var initialSelectionID: String? { live?.initialSelection.map { "list:\(title):\($0)" } }

    init(title: String, placeholder: String, module: XCastModule, layout: ResultLayout = .list,
         live: ModuleLiveList? = nil, provider: @escaping @MainActor () -> [ModuleCommand]) {
        self.title = title
        self.searchPlaceholder = placeholder
        self.module = module
        self.layout = layout
        self.live = live
        self.provider = provider
    }

    func didAppear() {
        guard let live else { return }
        live.didAppear()
        refreshTimer?.invalidate()
        refreshTimer = MainThread.repeating(every: live.refreshInterval, tolerance: live.refreshInterval * 0.2) { [weak self] in
            self?.onUpdate?()
        }
    }

    func didDisappear() {
        guard let live else { return }
        refreshTimer?.invalidate()
        refreshTimer = nil
        live.didDisappear()
    }

    func sections(for rawQuery: String) -> [ResultSection] {
        let query = rawQuery.trimmingCharacters(in: .whitespaces)
        let prefix = "list:\(title)"
        let commands = provider()
        hasDetail = commands.contains { $0.detail != nil }
        let allItems = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }
        var items = allItems
        if !query.isEmpty {
            let words = query.split(separator: " ").map { FuzzyMatcher.Query(String($0)) }
            let whole = FuzzyMatcher.Query(query)
            items = items.enumerated().compactMap { index, item -> (ResultItem, Double, Int)? in
                let candidates = [item.title] + item.keywords + [item.section ?? "", item.badge ?? ""]
                guard words.allSatisfy({ FuzzyMatcher.bestScore($0, candidates: candidates) != nil }) else { return nil }
                return (item, FuzzyMatcher.bestScore(whole, candidates: candidates) ?? 0, index)
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
            if items.contains(where: { $0.section != nil }) {
                let kept = Set(items.map(\.id))
                items = allItems.filter { kept.contains($0.id) }
            }
        }
        return Self.grouped(items)
    }

    private static func grouped(_ items: [ResultItem]) -> [ResultSection] {
        var out: [ResultSection] = []
        for item in items {
            if let last = out.indices.last, out[last].title == item.section {
                out[last].items.append(item)
            } else {
                out.append(ResultSection(id: "section-\(out.count)-\(item.section ?? "")", title: item.section, items: [item]))
            }
        }
        return out
    }
}
