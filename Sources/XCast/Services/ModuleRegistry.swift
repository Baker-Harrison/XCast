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
        let all = resolved.map(\.id)
        var enabled = Set<String>()
        for id in all {
            let key = ModuleRegistry.enabledKey(id)
            if context.preferences.object(forKey: key) == nil || context.preferences.bool(forKey: key) { enabled.insert(id) }
        }
        enabledIDs = enabled
    }

    private static func enabledKey(_ id: String) -> String { "module.\(id).enabled" }

    var active: [XCastModule] {
        modules.filter { enabledIDs.contains($0.id) }
    }

    func module(withID id: String) -> XCastModule? {
        active.first { $0.id == id }
    }

    func isEnabled(_ module: XCastModule) -> Bool {
        enabledIDs.contains(module.id)
    }

    func setEnabled(_ module: XCastModule, _ enabled: Bool) {
        let id = module.id
        defaults.set(enabled, forKey: ModuleRegistry.enabledKey(id))
        commandCache = nil
        if enabled {
            enabledIDs.insert(id)
            if !started.contains(id) { module.start(); started.insert(id) }
        } else {
            enabledIDs.remove(id)
            if started.contains(id) { module.stop(); started.remove(id) }
        }
    }

    func startEnabled(staggered: Bool = false) {
        let pending = modules.filter { enabledIDs.contains($0.id) && !started.contains($0.id) }
        guard staggered else {
            pending.forEach(startIfNeeded)
            return
        }
        for module in pending { MainThread.next { [weak self] in self?.startIfNeeded(module) } }
    }

    private func startIfNeeded(_ module: XCastModule) {
        guard enabledIDs.contains(module.id), !started.contains(module.id) else { return }
        module.start()
        started.insert(module.id)
    }

    func releaseMemory() { modules.forEach { $0.releaseMemory() } }

    func stopAll() {
        for module in modules where started.contains(module.id) { module.stop() }
        started.removeAll()
    }

    func missingRequiredPermissions() -> [Permission] {
        var needed: [Permission] = [.accessibility]
        for module in active {
            for p in module.permissions where p.required && !needed.contains(p.permission) {
                needed.append(p.permission)
            }
        }
        return needed.filter { !context.isGranted($0) }
    }

    func commandSections() -> [(id: String, name: String, items: [ResultItem])] {
        if let commandCache { return commandCache }
        let sections = active.map { module in
            (id: module.id, name: module.name, items: module.commands().map { ModuleItems.item($0, module: module) })
        }
        .filter { !$0.items.isEmpty }
        commandCache = sections
        return sections
    }

    func commandItems() -> [ResultItem] {
        commandSections().flatMap(\.items)
    }

    func livePills() -> [ModuleLivePill] {
        active.flatMap { $0.livePills() }.sorted { $0.priority > $1.priority }
    }

    func workspace(for moduleID: String) -> ModuleWorkspace? {
        module(withID: moduleID)?.workspace()
    }

    func highlightSections() -> [(id: String, name: String, items: [ResultItem])] {
        active.compactMap { module in
            let items = module.launcherHighlights().map { ModuleItems.item($0, module: module, idPrefix: "highlight:\(module.id)") }
            return items.isEmpty ? nil : (id: module.id, name: module.name, items: items)
        }
    }

    func fallbackItems(_ query: String) -> [ResultItem] {
        active.flatMap { module in module.fallbackResults(for: query).map { ModuleItems.item($0, module: module, idPrefix: "fallback:\(module.id)") } }
    }

    func queryItems(_ query: String) -> [ResultItem] {
        active.flatMap { module in module.results(for: query).map { ModuleItems.item($0, module: module) } }
    }

    func menuItems() -> [NSMenuItem] {
        active.flatMap { $0.menuItems() }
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
        let (moduleID, moduleName) = (module.id, module.name)
        let icon: ItemIcon
        switch command.icon.artwork {
        case .preview(let path): icon = .preview(path)
        case .fileIcon(let path): icon = .file(path)
        case nil: icon = .symbol(command.icon.symbol, command.icon.color)
        }
        let action: ItemAction
        switch command.action {
        case .run(let run):
            let symbol = command.icon.symbol
            action = ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") { vm in
                vm.close()
                let message = run()
                if let message { HUD.show(message, symbol: symbol) }
            }
        case .runInLauncher(let run):
            let symbol = command.icon.symbol
            action = ItemAction(command.presentation.actionTitle ?? command.title, symbol: "return") { _ in
                if let message = run() { HUD.show(message, symbol: symbol) }
            }
        case .list(let title, let placeholder, let provider):
            action = ItemAction("Open", symbol: "arrow.right") { vm in
                vm.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, provider: provider))
            }
        case .liveList(let title, let placeholder, let live, let provider):
            action = ItemAction(command.presentation.actionTitle ?? "Open", symbol: "arrow.right") { vm in
                vm.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, live: live, provider: provider))
            }
        case .grid(let title, let placeholder, let columns, let provider):
            action = ItemAction("Open", symbol: "arrow.right") { vm in
                vm.push(ModuleListScreen(title: title, placeholder: placeholder, module: module,
                                         layout: .grid(columns: max(1, columns)), provider: provider))
            }
        }
        let extras = command.extraActions.map { extra in
            ItemAction(extra.title, symbol: extra.symbol,
                       shortcut: extra.shortcut.map { KeyShortcut(key: $0.key, modifiers: $0.modifiers) },
                       isDestructive: extra.isDestructive, showsOnHover: extra.showsOnHover) { vm in
                if extra.keepsLauncherOpen {
                    let message = extra.run()
                    vm.refresh()
                    if let message { vm.showToast(message) }
                    return
                }
                vm.close()
                let message = extra.run()
                if let message { HUD.show(message, symbol: extra.symbol) }
            }
        }
        var item = ResultItem(id: "\(idPrefix ?? "module:\(moduleID)"):\(command.id)", title: command.title,
                              subtitle: command.subtitle, icon: icon, accessory: command.presentation.accessory ?? moduleName,
                              keywords: command.keywords + [moduleName],
                              detail: Self.detail(of: command),
                              actions: [action] + extras)
        switch command.presentation.style {
        case .row:
            break
        case .metric(let value, let caption):
            item.style = .metric(value: value, caption: caption, symbol: command.icon.symbol, color: command.icon.color)
        case .card(let id, let height, let view):
            item.style = .card(id: id, height: height, view: view)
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
        var items = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }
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
                items = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }.filter { kept.contains($0.id) }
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
