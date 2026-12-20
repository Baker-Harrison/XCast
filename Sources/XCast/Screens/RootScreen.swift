import AppKit
import Combine
import SwiftUI
import XCastCore
import XCastKit

@MainActor
final class RootScreen: LauncherScreen {
    let title = "XCast"
    let searchPlaceholder = "Search or run an action"
    var onUpdate: (() -> Void)?

    private let environment: AppEnvironment

    private var appCache: (version: Int, running: Set<String>, items: [ResultItem])?
    private var staticCache: [ResultItem]?
    private var runningPaths: Set<String>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    init(environment: AppEnvironment) {
        self.environment = environment
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(MainThread.observe(name, in: center) { [weak self] in self?.runningPaths = nil })
        }
        environment.scripts.$commands.dropFirst().sink { [weak self] _ in self?.staticCache = nil }.store(in: &cancellables)
        environment.quickLinks.$links.dropFirst().sink { [weak self] _ in self?.staticCache = nil }.store(in: &cancellables)
    }

    isolated deinit {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func releaseMemory() {
        appCache = nil
        staticCache = nil
        runningPaths = nil
    }

    private func currentRunningPaths() -> Set<String> {
        if let runningPaths { return runningPaths }
        let paths = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
        runningPaths = paths
        return paths
    }

    func sections(for rawQuery: String) -> [ResultSection] {
        let query = rawQuery.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            return []
        }
        let searchable = searchableItems()

        var sections: [ResultSection] = []

        if let calculation = Calculator.evaluate(query) {
            sections.append(ResultSection(id: "calculator", title: nil, items: [calculatorItem(calculation)]))
        }

        var direct: [ResultItem] = []
        if ["tools", "all tools"].contains(query.lowercased()) {
            direct.append(BuiltInCommands.command("all-tools", "All Tools", symbol: "square.grid.2x2", color: .primary,
                actions: [ItemAction("Open", symbol: "arrow.right") { [environment] in
                    $0.push(ToolDirectory(environment: environment))
                }]))
        }
        for link in environment.quickLinks.links where link.needsQuery {
            if let argument = link.argument(fromInput: query), let url = link.url(for: argument) {
                direct.append(ResultItem(id: "quicklink-direct:\(link.id)", title: "\(link.name): \(argument)",
                                         subtitle: url.host ?? url.absoluteString, icon: .symbol("magnifyingglass", .teal),
                                         accessory: "Quick Link",
                                         actions: [CommonActions.open(url, title: "Open \(link.name)"),
                                                   CommonActions.copy(url.absoluteString, title: "Copy URL")]))
            }
        }
        if let url = URLDetector.url(from: query) {
            direct.append(ResultItem(id: "open-url", title: "Open \(url.absoluteString)", icon: .symbol("safari.fill", .blue),
                                     accessory: "URL",
                                     actions: [CommonActions.open(url), CommonActions.copy(url.absoluteString, title: "Copy URL")]))
        }
        direct += environment.modules.queryItems(query)
        if query.hasPrefix("/") || query.hasPrefix("~") {
            let path = (query as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path) {
                direct.append(fileItem(path: path, id: "open-path"))
            }
        }
        if !direct.isEmpty {
            sections.append(ResultSection(id: "direct", title: nil, items: direct))
        }

        let directIDs = Set(direct.map(\.id))
        let ranked = RootRanking.rank(searchable, query: query, usage: environment.usage, focused: true)
        let matches = ranked.filter { item in
            if directIDs.contains(item.id) { return false }
            if item.id == "tool:media" && directIDs.contains("module:media:now-playing") { return false }
            return true
        }
        if !matches.isEmpty {
            sections.append(ResultSection(id: "results", title: nil, items: Array(matches.prefix(6))))
        }
        guard sections.isEmpty else { return sections }
        let fallbacks = fallbackItems(query)
        if var fallback = fallbacks.first {
            let alternatives = fallbacks.dropFirst()
            for alternative in alternatives {
                guard var action = alternative.actions.first else { continue }
                action.title = alternative.title
                fallback.actions.append(action)
            }
            fallback.subtitle = nil
            fallback.accessory = nil
            sections.append(ResultSection(id: "fallback", title: nil, items: [fallback]))
        }
        return sections
    }

    func directorySections() -> [ResultSection] {
        let pins = environment.pinnedCommandIDs
        let wanted = Set(pins)
        let index = Dictionary(searchableItems().filter { wanted.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pinned = pins.compactMap { index[$0] }.map(Self.asRow)
        var sections: [ResultSection] = []
        if let setup = setupItem() { sections.append(ResultSection(id: "setup", title: nil, items: [setup])) }
        if !pinned.isEmpty { sections.append(ResultSection(id: "pinned", title: "Pinned", items: pinned)) }
        return sections
    }

    static func asRow(_ item: ResultItem) -> ResultItem {
        switch item.style {
        case let .metric(value, _, _, _):
            var row = item
            row.style = .standard
            row.accessory = value == "…" ? nil : value
            return row
        case .card:
            var row = item
            row.style = .standard
            return row
        case .standard, .calculation:
            return item
        }
    }

    private func setupItem() -> ResultItem? {
        let missing = environment.modules.missingRequiredPermissions()
        guard !missing.isEmpty else { return nil }
        let names = missing.map(\.title)
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return ResultItem(id: "setup:permissions", title: "Finish Setting Up XCast",
                          subtitle: "Allow \(list)", icon: .symbol("hand.raised.fill", .blue), accessory: "Setup",
                          actions: [ItemAction("Review Permissions", symbol: "arrow.right") { vm in
                              vm.close()
                              vm.environment.host.openPermissions()
                          }])
    }

    private func searchableItems() -> [ResultItem] {
        appItems() + staticItems() + ToolDirectory.destinations(environment) + environment.modules.commandItems()
    }

    private func staticItems() -> [ResultItem] {
        if let staticCache { return staticCache }
        let items = BuiltInCommands.all(environment: environment) + scriptItems() + quickLinkItems()
        staticCache = items
        return items
    }

    private func appItems() -> [ResultItem] {
        let running = currentRunningPaths()
        let version = environment.appIndex.version
        if let cache = appCache, cache.version == version, cache.running == running { return cache.items }
        let items = buildAppItems(running: running)
        appCache = (version, running, items)
        return items
    }

    private func buildAppItems(running: Set<String>) -> [ResultItem] {
        environment.appIndex.apps.map { app in
            let url = URL(fileURLWithPath: app.path)
            let isRunning = running.contains(app.path)
            var actions = [
                ItemAction(isRunning ? "Switch to App" : "Open App", symbol: "arrow.up.forward.app") {
                    $0.close(); NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                },
                CommonActions.revealInFinder(app.path),
                CommonActions.copyPath(app.path)
            ]
            if isRunning {
                let matching = { NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.resolvingSymlinksInPath().path == app.path } }
                actions.append(ItemAction("Quit Application", symbol: "xmark.circle", shortcut: .control("q")) {
                    matching().forEach { $0.terminate() }; $0.closeWithHUD("Quit \(app.name)")
                })
                actions.append(ItemAction("Hide Application", symbol: "eye.slash", shortcut: .control("h")) {
                    matching().forEach { $0.hide() }; $0.close()
                })
            }
            actions.append(ItemAction("Reset Ranking", symbol: "arrow.counterclockwise") {
                $0.environment.usage.remove("app:\(app.path)"); $0.showToast("Ranking reset"); $0.refresh()
            })
            let keywords = [app.alternateName, app.bundleIdentifier?.split(separator: ".").last.map(String.init)].compactMap { $0 }
            return ResultItem(id: "app:\(app.path)", title: app.name, subtitle: nil, icon: .file(app.path),
                              accessory: isRunning ? "Running" : nil, keywords: keywords, actions: actions)
        }
    }

    private func scriptItems() -> [ResultItem] {
        let env = environment
        return env.scripts.commands.map { script in
            let icon: ItemIcon = script.icon.map { $0.count <= 2 ? .text($0) : .symbol("terminal.fill", .gray) } ?? .symbol("terminal.fill", .gray)
            return ResultItem(id: "script:\(script.path)", title: script.title, subtitle: script.packageName, icon: icon, accessory: nil,
                              keywords: [script.description ?? "", URL(fileURLWithPath: script.path).lastPathComponent],
                              actions: [
                                ItemAction("Run Script", symbol: "play.fill") { ScriptRunnerFlow.start(script, environment: env, vm: $0) },
                                ItemAction("Edit Script", symbol: "pencil", shortcut: .command("e")) {
                                    $0.close(); NSWorkspace.shared.open(URL(fileURLWithPath: script.path))
                                },
                                CommonActions.revealInFinder(script.path),
                                CommonActions.copyPath(script.path)
                              ])
        }
    }

    private func quickLinkItems() -> [ResultItem] {
        environment.quickLinks.links.map { QuickLinksScreen.item(for: $0, idPrefix: "quicklink") }
    }

    private func calculatorItem(_ calc: Calculation) -> ResultItem {
        let (subtitle, exprCap, resCap): (String, String, String) = switch calc.kind {
        case .arithmetic: (calc.input, "Expression", "Result")
        case .conversion(let from, let to): ("\(calc.input) (\(from) → \(to))", from, to)
        }
        var item = ResultItem(id: "calculator", title: calc.formatted, subtitle: subtitle,
                              icon: .symbol("equal.square.fill", .orange), accessory: "Calculator",
                              actions: [
                                ItemAction("Copy Answer", symbol: "doc.on.doc") { $0.copy(calc.plainValue, message: "Copied \(calc.plainValue)") },
                                ItemAction("Paste Answer", symbol: "doc.on.clipboard") { $0.paste(calc.plainValue) },
                                CommonActions.copy(calc.formatted, title: "Copy Answer with Units", shortcut: .commandShift("c")),
                                CommonActions.copy("\(calc.input) = \(calc.formatted)", title: "Copy Equation", shortcut: .commandShift("e"))
                              ])
        item.style = .calculation(expression: calc.input, expressionCaption: exprCap, resultCaption: resCap)
        return item
    }

    private func fileItem(path: String, id: String) -> ResultItem {
        let url = URL(fileURLWithPath: path)
        return ResultItem(id: id, title: url.lastPathComponent, subtitle: (path as NSString).abbreviatingWithTildeInPath,
                          icon: .file(path), accessory: "File",
                          actions: [CommonActions.open(url), CommonActions.revealInFinder(path),
                                    CommonActions.quickLook(path), CommonActions.copyPath(path)])
    }

    private func fallbackItems(_ query: String) -> [ResultItem] {
        var items = environment.modules.fallbackItems(query)
        for link in environment.quickLinks.searchLinks.prefix(3) {
            guard let url = link.url(for: query) else { continue }
            items.append(ResultItem(id: "fallback:\(link.id)", title: link.name, subtitle: "“\(query)”",
                                    icon: .symbol("magnifyingglass", .teal), accessory: "Quick Link",
                                    actions: [CommonActions.open(url), CommonActions.copy(url.absoluteString, title: "Copy URL")]))
        }
        let env = environment
        items.append(ResultItem(id: "fallback:files", title: "Search Files", subtitle: "“\(query)”",
                                icon: .symbol("doc.text.magnifyingglass", .blue), accessory: nil,
                                actions: [ItemAction("Search Files", symbol: "arrow.right") {
                                    $0.push(FileSearchScreen(environment: env)); $0.query = query
                                }]))
        items.append(ResultItem(id: "fallback:emoji", title: "Search Emoji", subtitle: "“\(query)”",
                                icon: .symbol("face.smiling.inverse", .yellow), accessory: nil,
                                actions: [ItemAction("Search Emoji", symbol: "arrow.right") {
                                    $0.push(EmojiScreen()); $0.query = query
                                }]))
        return items
    }
}

