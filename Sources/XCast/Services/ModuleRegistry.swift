import AppKit
import AwakeKit
import CaptureKit
import Combine
import FocusKit
import MonitorKit
import SwitcherKit
import PDFLibraryKit
import XCastCore
import XCastKit
import WindowsKit

/// Every built-in module, and which ones are turned on.
///
/// Modules are main-actor objects; XCast's launcher code always runs on the main
/// thread, so calls into them are wrapped in `MainActor.assumeIsolated`.
final class ModuleRegistry: ObservableObject {
    let modules: [XCastModule]
    @Published private(set) var enabledIDs: Set<String>
    private let defaults = UserDefaults.standard
    private var started = Set<String>()
    /// Module commands, built once per launcher opening rather than on every keystroke.
    private var commandCache: [(id: String, name: String, items: [ResultItem])]?

    /// Drops cached commands; the launcher calls this when it opens and when it refreshes.
    func invalidateCommands() { commandCache = nil }

    init() {
        let modules: [XCastModule] = MainActor.assumeIsolated {
            // Sidebar and launcher order.
            [CaptureModule(), WindowsModule(), SwitcherModule(), MonitorModule(), FocusModule(), AwakeModule(), PDFLibraryModule()]
        }
        self.modules = modules
        let all = MainActor.assumeIsolated { modules.map(\.id) }
        var enabled = Set<String>()
        for id in all {
            let key = ModuleRegistry.enabledKey(id)
            if defaults.object(forKey: key) == nil || defaults.bool(forKey: key) { enabled.insert(id) }
        }
        enabledIDs = enabled
    }

    private static func enabledKey(_ id: String) -> String { "module.\(id).enabled" }

    var active: [XCastModule] {
        MainActor.assumeIsolated { modules.filter { enabledIDs.contains($0.id) } }
    }

    func isEnabled(_ module: XCastModule) -> Bool {
        MainActor.assumeIsolated { enabledIDs.contains(module.id) }
    }

    func setEnabled(_ module: XCastModule, _ enabled: Bool) {
        MainActor.assumeIsolated {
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
    }

    func startEnabled() {
        MainActor.assumeIsolated {
            for module in modules where enabledIDs.contains(module.id) && !started.contains(module.id) {
                module.start()
                started.insert(module.id)
            }
        }
    }

    func stopAll() {
        MainActor.assumeIsolated {
            for module in modules where started.contains(module.id) { module.stop() }
            started.removeAll()
        }
    }

    /// Required permissions that enabled modules (and XCast) still lack.
    func missingRequiredPermissions() -> [Permission] {
        MainActor.assumeIsolated {
            var needed: [Permission] = [.accessibility]
            for module in active {
                for p in module.permissions where p.required && !needed.contains(p.permission) {
                    needed.append(p.permission)
                }
            }
            return needed.filter { $0.status != .granted }
        }
    }

    // MARK: Launcher

    /// Commands grouped by module, for the launcher's empty state.
    func commandSections() -> [(id: String, name: String, items: [ResultItem])] {
        if let commandCache { return commandCache }
        let sections = MainActor.assumeIsolated {
            active.map { module in
                (id: module.id, name: module.name, items: module.commands().map { ModuleItems.item($0, module: module) })
            }
            .filter { !$0.items.isEmpty }
        }
        commandCache = sections
        return sections
    }

    func commandItems() -> [ResultItem] {
        commandSections().flatMap(\.items)
    }

    func queryItems(_ query: String) -> [ResultItem] {
        MainActor.assumeIsolated {
            active.flatMap { module in module.results(for: query).map { ModuleItems.item($0, module: module) } }
        }
    }

    func menuItems() -> [NSMenuItem] {
        // NSMenuItem isn't Sendable, so it can't be the closure's return value.
        nonisolated(unsafe) var items: [NSMenuItem] = []
        MainActor.assumeIsolated { items = active.flatMap { $0.menuItems() } }
        return items
    }
}

/// Turns module commands into launcher rows.
enum ModuleItems {
    static func item(_ command: ModuleCommand, module: XCastModule, idPrefix: String? = nil) -> ResultItem {
        let (moduleID, moduleName) = MainActor.assumeIsolated { (module.id, module.name) }
        let icon: ItemIcon = command.previewPath.map { .preview($0) }
            ?? command.iconPath.map { .file($0) } ?? .symbol(command.symbol, command.color)
        let action: ItemAction
        switch command.action {
        case .run(let run):
            let symbol = command.symbol
            action = ItemAction(command.actionTitle ?? command.title, symbol: "return") { vm in
                vm.close()
                let message = MainActor.assumeIsolated { run() }
                if let message { HUD.show(message, symbol: symbol) }
            }
        case .list(let title, let placeholder, let provider):
            action = ItemAction("Open", symbol: "arrow.right") { vm in
                vm.push(ModuleListScreen(title: title, placeholder: placeholder, module: module, provider: provider))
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
                    let message = MainActor.assumeIsolated { extra.run() }
                    vm.refresh()
                    if let message { vm.showToast(message) }
                    return
                }
                vm.close()
                let message = MainActor.assumeIsolated { extra.run() }
                if let message { HUD.show(message, symbol: extra.symbol) }
            }
        }
        var item = ResultItem(id: "\(idPrefix ?? "module:\(moduleID)"):\(command.id)", title: command.title,
                              subtitle: command.subtitle, icon: icon, accessory: command.accessory ?? moduleName,
                              keywords: command.keywords + [moduleName],
                              detail: command.detail.map { ItemDetail(text: $0, previewPath: command.previewPath) },
                              actions: [action] + extras)
        if case .metric(let value, let caption) = command.display {
            item.style = .metric(value: value, caption: caption, symbol: command.symbol, color: command.color)
        }
        item.badge = command.badge
        item.section = command.section
        item.filePath = command.previewPath
        return item
    }
}

/// A searchable list of a module's commands (durations, running apps…).
final class ModuleListScreen: LauncherScreen {
    let title: String
    let searchPlaceholder: String
    var onUpdate: (() -> Void)?
    private let module: XCastModule
    private let provider: @MainActor () -> [ModuleCommand]
    private var hasDetail = false
    let layout: ResultLayout
    var showsDetailPane: Bool { layout == .list && hasDetail }

    init(title: String, placeholder: String, module: XCastModule, layout: ResultLayout = .list,
         provider: @escaping @MainActor () -> [ModuleCommand]) {
        self.title = title
        self.searchPlaceholder = placeholder
        self.module = module
        self.layout = layout
        self.provider = provider
    }

    func sections(for rawQuery: String) -> [ResultSection] {
        let query = rawQuery.trimmingCharacters(in: .whitespaces)
        let prefix = "list:\(title)"
        let commands = MainActor.assumeIsolated { provider() }
        hasDetail = commands.contains { $0.detail != nil }
        var items = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }
        if !query.isEmpty {
            // Every word must match ("gif today"); ranked by the best single match, stable for ties.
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
                // Keep the date grouping while filtering, in the original order.
                let kept = Set(items.map(\.id))
                items = commands.map { ModuleItems.item($0, module: module, idPrefix: prefix) }.filter { kept.contains($0.id) }
            }
        }
        return Self.grouped(items)
    }

    /// Consecutive items with the same `section` become one titled section.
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
