import AppKit
import AwakeKit
import CaptureKit
import Combine
import FocusKit
import MediaKit
import MonitorKit
import PDFLibraryKit
import SwitcherKit
import WindowsKit
import XCastCore
import XCastKit

@MainActor
final class ModuleRegistry: ObservableObject {
    let monitorInspector = WorkspaceInspector()
    let modules: [XCastModule]
    @Published private(set) var enabledIDs: Set<String>
    private let context: ModuleContext
    private var startupGeneration = 0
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
        let resolved = modules ?? Self.builtInModules(context: context)
        self.modules = resolved
        enabledIDs = Set(resolved.map(\.id).filter {
            let key = "module.\($0).enabled"
            return context.preferences.object(forKey: key) == nil || context.preferences.bool(forKey: key)
        })
    }

    var active: [XCastModule] { modules.filter { enabledIDs.contains($0.id) } }
    func module(withID id: String) -> XCastModule? { active.first { $0.id == id } }
    func isEnabled(_ module: XCastModule) -> Bool { enabledIDs.contains(module.id) }

    func setEnabled(_ module: XCastModule, _ enabled: Bool) {
        let id = module.id
        context.preferences.set(enabled, forKey: "module.\(id).enabled")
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
        let generation = startupGeneration
        for m in pending {
            MainThread.next { [weak self] in
                guard let self, generation == startupGeneration else { return }
                startIfNeeded(m)
            }
        }
    }

    private func startIfNeeded(_ module: XCastModule) {
        guard enabledIDs.contains(module.id), !started.contains(module.id) else { return }
        module.start(); started.insert(module.id)
    }

    func releaseMemory() { modules.forEach { $0.releaseMemory() } }
    func finishBlockingChanges() async -> String? {
        await modules.compactMap { $0 as? FocusModule }.first?.finishBlockingChanges()
    }

    func stopAll() { startupGeneration += 1; monitorInspector.close(); modules.filter { started.contains($0.id) }.forEach { $0.stop() }; started.removeAll() }

    func missingRequiredPermissions() -> [Permission] {
        var needed: [Permission] = [.accessibility]
        for p in active.flatMap(\.permissions) where p.required && !needed.contains(p.permission) { needed.append(p.permission) }
        return needed.filter { !context.isGranted($0) }
    }

    func commandSections() -> [(id: String, name: String, items: [ResultItem])] {
        if let commandCache { return commandCache }
        let sections = active.map { m in (id: m.id, name: m.name, items: m.commands().map { ModuleItems.item($0, module: m) }) }.filter { !$0.items.isEmpty }
        commandCache = sections; return sections
    }

    func commandItems() -> [ResultItem] { commandSections().flatMap(\.items) }
    func livePills() -> [ModuleLivePill] { active.flatMap { $0.livePills() }.sorted { $0.priority > $1.priority } }
    func workspace(for moduleID: String) -> ModuleWorkspace? { module(withID: moduleID)?.workspace() }
    func menuItems() -> [NSMenuItem] { active.flatMap { $0.menuItems() } }
    func fallbackItems(_ query: String) -> [ResultItem] { active.flatMap { m in m.fallbackResults(for: query).map { ModuleItems.item($0, module: m, idPrefix: "fallback:\(m.id)") } } }
    func queryItems(_ query: String) -> [ResultItem] {
        let wantsPlayback = ["now playing", "spotify", "music", "media", "player"].contains(query.lowercased())
        return active.filter { $0.id == "pdfs" || ($0.id == "media" && wantsPlayback) }
            .flatMap { module in module.results(for: query).map { ModuleItems.item($0, module: module) } }
    }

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
            let cmdIDs = Set(ids.filter { $0.hasPrefix(prefix + ":") })
            if !cmdIDs.isEmpty {
                for cmd in module.results(for: query) where cmdIDs.contains("\(prefix):\(cmd.id)") {
                    let item = ModuleItems.item(cmd, module: module); updated[item.id] = item
                }
                if !cmdIDs.allSatisfy({ updated[$0] != nil }) {
                    for cmd in module.commands() where cmdIDs.contains("\(prefix):\(cmd.id)") && updated["\(prefix):\(cmd.id)"] == nil {
                        updated["\(prefix):\(cmd.id)"] = ModuleItems.item(cmd, module: module)
                    }
                }
            }
            let hl = "highlight:\(module.id)"
            if ids.contains(where: { $0.hasPrefix(hl + ":") }) {
                for cmd in module.launcherHighlights() where ids.contains("\(hl):\(cmd.id)") {
                    let item = ModuleItems.item(cmd, module: module, idPrefix: hl); updated[item.id] = item
                }
            }
        }
        return updated
    }
}

@MainActor
enum ModuleItems {
    static func item(_ command: ModuleCommand, module: XCastModule, idPrefix: String? = nil) -> ResultItem {
        let icon: ItemIcon = switch command.icon.artwork {
        case .preview(let path): .preview(path)
        case .fileIcon(let path): .file(path)
        case nil: .symbol(command.icon.symbol, command.icon.color)
        }
        let sym = command.icon.symbol
        let action: ItemAction = switch command.action {
        case .run(let run): ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") { $0.close(); if let msg = run() { HUD.show(msg, symbol: sym) } }
        case .runInLauncher(let run): ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") { _ in if let msg = run() { HUD.show(msg, symbol: sym) } }
        case .list(let t, let p, let prov): ItemAction("Open", symbol: "arrow.right") { $0.push(ModuleListScreen(title: t, placeholder: p, module: module, provider: prov)) }
        case .liveList(let t, let p, let live, let prov): ItemAction(command.presentation.actionTitle ?? "Open", symbol: "arrow.right") { $0.push(ModuleListScreen(title: t, placeholder: p, module: module, live: live, provider: prov)) }
        case .grid(let t, let p, let cols, let prov): ItemAction("Open", symbol: "arrow.right") { $0.push(ModuleListScreen(title: t, placeholder: p, module: module, layout: .grid(columns: max(1, cols)), provider: prov)) }
        }
        let extras = command.extraActions.map { e in
            ItemAction(e.title, symbol: e.symbol, shortcut: e.shortcut, isDestructive: e.isDestructive, showsOnHover: e.showsOnHover) { vm in
                if e.keepsLauncherOpen { let msg = e.run(); vm.refresh(); if let msg { vm.showToast(msg) } }
                else { vm.close(); if let msg = e.run() { HUD.show(msg, symbol: e.symbol) } }
            }
        }
        let detail: ItemDetail? = switch command.detail {
        case .view(let build): ItemDetail(text: "", view: build())
        case .text(let text): ItemDetail(text: text, previewPath: command.icon.previewPath)
        case nil: nil
        }
        var item = ResultItem(id: "\(idPrefix ?? "module:\(module.id)"):\(command.id)", title: command.title, subtitle: command.subtitle,
                              icon: icon, accessory: command.presentation.accessory ?? module.name, keywords: command.keywords + [module.name], detail: detail, actions: [action] + extras)
        switch command.presentation.style {
        case .row: break
        case .metric(let value, let caption): item.style = .metric(value: value, caption: caption, symbol: sym, color: command.icon.color)
        case .card(let id, let height, let view): item.style = .card(id: id, height: height, view: view)
        }
        item.badge = command.presentation.badge; item.section = command.presentation.section; item.filePath = command.icon.previewPath
        return item
    }
}

final class ModuleListScreen: LauncherScreen {
    let title: String; let searchPlaceholder: String; var onUpdate: (() -> Void)?
    private let module: XCastModule; private let provider: @MainActor () -> [ModuleCommand]
    private var hasDetail = false; private let live: ModuleLiveList?; private var refreshTimer: Timer?
    let layout: ResultLayout
    var moduleID: String? { module.id }
    var showsDetailPane: Bool { layout == .list && hasDetail }
    var initialSelectionID: String? { live?.initialSelection.map { "list:\(title):\($0)" } }

    init(title: String, placeholder: String, module: XCastModule, layout: ResultLayout = .list,
         live: ModuleLiveList? = nil, provider: @escaping @MainActor () -> [ModuleCommand]) {
        self.title = title; self.searchPlaceholder = placeholder; self.module = module; self.layout = layout; self.live = live; self.provider = provider
    }

    func didAppear() {
        guard let live else { return }
        live.didAppear(); refreshTimer?.invalidate()
        refreshTimer = MainThread.repeating(every: live.refreshInterval, tolerance: live.refreshInterval * 0.2) { [weak self] in self?.onUpdate?() }
    }

    func didDisappear() { guard let live else { return }; refreshTimer?.invalidate(); refreshTimer = nil; live.didDisappear() }

    func sections(for rawQuery: String) -> [ResultSection] {
        let query = rawQuery.trimmingCharacters(in: .whitespaces), prefix = "list:\(title)", commands = provider()
        hasDetail = commands.contains { $0.detail != nil }
        let allItems = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }
        var items = allItems
        if !query.isEmpty {
            let prepared = FuzzyMatcher.WordQuery(query)
            items = items.enumerated().compactMap { idx, item -> (ResultItem, Double, Int)? in
                let cands = [item.title] + item.keywords + [item.section ?? "", item.badge ?? ""]
                guard let score = prepared.score(candidates: cands) else { return nil }
                return (item, score, idx)
            }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.map(\.0)
            if items.contains(where: { $0.section != nil }) {
                let kept = Set(items.map(\.id)); items = allItems.filter { kept.contains($0.id) }
            }
        }
        var out: [ResultSection] = []
        for item in items {
            if let last = out.indices.last, out[last].title == item.section { out[last].items.append(item) }
            else { out.append(ResultSection(id: "section-\(out.count)-\(item.section ?? "")", title: item.section, items: [item])) }
        }
        return out
    }
}
