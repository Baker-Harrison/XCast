import AppKit
import SwiftUI
import XCastCore
import XCastKit

@MainActor
final class RootScreen: LauncherScreen {
    let title = "XCast"
    let searchPlaceholder = "Search apps, windows, commands, files…"
    var onUpdate: (() -> Void)?

    private let environment: AppEnvironment

    private var appCache: (version: Int, running: Set<String>, items: [ResultItem])?
    private var staticCache: (stamp: Date, items: [ResultItem])?
    private var runningPaths: Set<String>?
    private var workspaceObservers: [NSObjectProtocol] = []

    init(environment: AppEnvironment) {
        self.environment = environment
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(MainThread.observe(name, in: center) { [weak self] in self?.runningPaths = nil })
        }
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
        let searchable = searchableItems()

        if query.isEmpty {
            return emptyQuerySections(searchable)
        }

        var sections: [ResultSection] = []

        if let calculation = Calculator.evaluate(query) {
            sections.append(ResultSection(id: "calculator", title: "Calculator", items: [calculatorItem(calculation)]))
        }

        var direct: [ResultItem] = []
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

        let ranked = RootRanking.rank(searchable, query: query, usage: environment.usage)
        if !ranked.isEmpty {
            sections.append(ResultSection(id: "results", title: "Results", items: ranked))
        }

        sections.append(ResultSection(id: "fallback", title: "Use “\(query)” with…", items: fallbackItems(query)))
        return sections
    }

    private func emptyQuerySections(_ searchable: [ResultItem]) -> [ResultSection] {
        let byID = Dictionary(searchable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let suggestionIDs = environment.usage.predictions(limit: 6)
        let suggestions = suggestionIDs.compactMap { byID[$0] }.map(Self.asRow)
        let suggested = Set(suggestions.map(\.id))

        var sections: [ResultSection] = []
        if let setup = setupItem() {
            sections.append(ResultSection(id: "setup", title: nil, items: [setup]))
        }
        if !suggestions.isEmpty {
            sections.append(ResultSection(id: "suggestions", title: "Frequent", items: suggestions))
        }
        let quick = curatedQuickActions(excluding: suggested)
        if !quick.isEmpty {
            sections.append(ResultSection(id: "quick-actions", title: "Quick Actions", items: quick))
        }
        return sections
    }

    private func curatedQuickActions(excluding suggested: Set<String>) -> [ResultItem] {
        let env = environment
        var items: [ResultItem] = [
            ResultItem(id: "cmd:search-files", title: "Search Files", subtitle: "Find documents across your Mac",
                       icon: .symbol("doc.text.magnifyingglass", .blue),
                       actions: [ItemAction("Search Files", symbol: "arrow.right") { vm in
                           vm.push(FileSearchScreen(environment: env))
                       }]),
            ResultItem(id: "cmd:search-snippets", title: "Snippets", subtitle: "Expand and manage text snippets",
                       icon: .symbol("text.quote", .purple),
                       actions: [ItemAction("Open Snippets", symbol: "arrow.right") { vm in
                           vm.push(SnippetsScreen(environment: env))
                       }]),
            ResultItem(id: "cmd:search-quicklinks", title: "Quick Links", subtitle: "Open saved web searches and links",
                       icon: .symbol("link", .teal),
                       actions: [ItemAction("Open Quick Links", symbol: "arrow.right") { vm in
                           vm.push(QuickLinksScreen(environment: env))
                       }]),
            ResultItem(id: "cmd:search-emoji", title: "Emoji & Symbols", subtitle: "Browse and paste emoji",
                       icon: .symbol("face.smiling.inverse", .yellow),
                       actions: [ItemAction("Open Emoji", symbol: "arrow.right") { vm in
                           vm.push(EmojiScreen())
                       }]),
        ]
        if let switcher = env.modules.module(withID: "switcher"),
           let cmd = switcher.commands().first(where: { $0.id == "switch" }) {
            items.append(ModuleItems.item(cmd, module: switcher))
        }
        if let pdfs = env.modules.module(withID: "pdfs"),
           let cmd = pdfs.commands().first(where: { $0.id == "recent" }) {
            items.append(ModuleItems.item(cmd, module: pdfs))
        }
        items.append(ResultItem(id: "cmd:settings", title: "XCast Settings", subtitle: "Preferences, modules and hotkeys",
                                icon: .symbol("gearshape.fill", .gray), accessory: "⌘,",
                                actions: [ItemAction("Open Settings", symbol: "gearshape") { vm in vm.openSettings() }]))
        return items.filter { !suggested.contains($0.id) }
    }

    private static func asRow(_ item: ResultItem) -> ResultItem {
        switch item.style {
        case let .metric(value, caption, _, _):
            var row = item
            row.style = .standard
            row.accessory = "\(caption) \(value)"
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

    private static let staticItemsLifetime: TimeInterval = 0.5

    private func searchableItems() -> [ResultItem] {
        appItems() + staticItems() + environment.modules.commandItems()
    }

    private func staticItems() -> [ResultItem] {
        let now = Date()
        if let cache = staticCache, now.timeIntervalSince(cache.stamp) < Self.staticItemsLifetime { return cache.items }
        let items = BuiltInCommands.all(environment: environment) + scriptItems() + quickLinkItems()
        staticCache = (now, items)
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
            var actions = [
                ItemAction("Open Application", symbol: "arrow.up.forward.app") { vm in
                    vm.close()
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                },
                CommonActions.revealInFinder(app.path),
                CommonActions.copyPath(app.path)
            ]
            let isRunning = running.contains(app.path)
            if isRunning {
                actions.append(ItemAction("Quit Application", symbol: "xmark.circle", shortcut: .control("q")) { vm in
                    for runningApp in NSWorkspace.shared.runningApplications
                    where runningApp.bundleURL?.resolvingSymlinksInPath().path == app.path {
                        runningApp.terminate()
                    }
                    vm.closeWithHUD("Quit \(app.name)")
                })
                actions.append(ItemAction("Hide Application", symbol: "eye.slash", shortcut: .control("h")) { vm in
                    for runningApp in NSWorkspace.shared.runningApplications
                    where runningApp.bundleURL?.resolvingSymlinksInPath().path == app.path {
                        runningApp.hide()
                    }
                    vm.close()
                })
            }
            actions.append(ItemAction("Reset Ranking", symbol: "arrow.counterclockwise") { vm in
                vm.environment.usage.remove("app:\(app.path)")
                vm.showToast("Ranking reset")
                vm.refresh()
            })
            var keywords: [String] = []
            if let alternate = app.alternateName { keywords.append(alternate) }
            if let bundleID = app.bundleIdentifier, let last = bundleID.split(separator: ".").last { keywords.append(String(last)) }
            return ResultItem(id: "app:\(app.path)", title: app.name,
                              subtitle: nil,
                              icon: .file(app.path), accessory: isRunning ? "Running" : nil,
                              keywords: keywords, actions: actions)
        }
    }

    private func scriptItems() -> [ResultItem] {
        environment.scripts.commands.map { script in
            let icon: ItemIcon = script.icon.map { $0.count <= 2 ? ItemIcon.text($0) : .symbol("terminal.fill", .gray) }
                ?? .symbol("terminal.fill", .gray)
            return ResultItem(id: "script:\(script.path)", title: script.title,
                              subtitle: script.packageName, icon: icon, accessory: nil,
                              keywords: [script.description ?? "", URL(fileURLWithPath: script.path).lastPathComponent],
                              actions: [
                                ItemAction("Run Script", symbol: "play.fill") { vm in
                                    ScriptRunnerFlow.start(script, environment: self.environment, vm: vm)
                                },
                                ItemAction("Edit Script", symbol: "pencil", shortcut: .command("e")) { vm in
                                    vm.close()
                                    NSWorkspace.shared.open(URL(fileURLWithPath: script.path))
                                },
                                CommonActions.revealInFinder(script.path),
                                CommonActions.copyPath(script.path)
                              ])
        }
    }

    private func quickLinkItems() -> [ResultItem] {
        environment.quickLinks.links.map { link in
            QuickLinksScreen.item(for: link, idPrefix: "quicklink")
        }
    }

    private func calculatorItem(_ calc: Calculation) -> ResultItem {
        let subtitle: String
        let style: ItemStyle
        switch calc.kind {
        case .arithmetic:
            subtitle = calc.input
            style = .calculation(expression: calc.input, expressionCaption: "Expression", resultCaption: "Result")
        case .conversion(let from, let to):
            subtitle = "\(calc.input) (\(from) → \(to))"
            style = .calculation(expression: calc.input, expressionCaption: from, resultCaption: to)
        }
        var item = ResultItem(id: "calculator", title: calc.formatted, subtitle: subtitle,
                          icon: .symbol("equal.square.fill", .orange), accessory: "Calculator",
                          actions: [
                            ItemAction("Copy Answer", symbol: "doc.on.doc") { vm in
                                vm.copy(calc.plainValue, message: "Copied \(calc.plainValue)")
                            },
                            ItemAction("Paste Answer", symbol: "doc.on.clipboard") { vm in vm.paste(calc.plainValue) },
                            CommonActions.copy(calc.formatted, title: "Copy Answer with Units", shortcut: .commandShift("c")),
                            CommonActions.copy("\(calc.input) = \(calc.formatted)", title: "Copy Equation", shortcut: .commandShift("e"))
                          ])
        item.style = style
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
                                actions: [ItemAction("Search Files", symbol: "arrow.right") { vm in
                                    let screen = FileSearchScreen(environment: env)
                                    vm.push(screen)
                                    vm.query = query
                                }]))
        items.append(ResultItem(id: "fallback:emoji", title: "Search Emoji", subtitle: "“\(query)”",
                                icon: .symbol("face.smiling.inverse", .yellow), accessory: nil,
                                actions: [ItemAction("Search Emoji", symbol: "arrow.right") { vm in
                                    vm.push(EmojiScreen())
                                    vm.query = query
                                }]))
        return items
    }
}

