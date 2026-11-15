import AppKit
import SwiftUI
import XCastCore
import XCastKit

/// The main search: apps, commands, scripts, quick links, calculator and fallbacks.
final class RootScreen: LauncherScreen {
    let title = "XCast"
    let searchPlaceholder = "Search for apps and commands…"
    var onUpdate: (() -> Void)?

    private let environment: AppEnvironment

    /// App rows are rebuilt only when the app list or the set of running apps changes,
    /// not on every keystroke.
    private var appCache: (version: Int, running: Set<String>, items: [ResultItem])?
    private var runningPaths: Set<String>?
    private var workspaceObservers: [NSObjectProtocol] = []

    init(environment: AppEnvironment) {
        self.environment = environment
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.runningPaths = nil
            })
        }
    }

    deinit {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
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

        var scored: [(item: ResultItem, score: Double)] = []
        let prepared = FuzzyMatcher.Query(query)
        for item in searchable {
            guard let match = FuzzyMatcher.bestScore(prepared, candidates: [item.title] + item.keywords) else { continue }
            let total = match + 0.3 * environment.frecency.score(for: item.id)
            if total > 0.2 { scored.append((item: item, score: total)) }
        }
        scored.sort { lhs, rhs in
            if lhs.score == rhs.score { return lhs.item.title < rhs.item.title }
            return lhs.score > rhs.score
        }
        let ranked: [ResultItem] = scored.prefix(40).map { $0.item }
        if !ranked.isEmpty {
            sections.append(ResultSection(id: "results", title: "Results", items: ranked))
        }

        sections.append(ResultSection(id: "fallback", title: "Use “\(query)” with…", items: fallbackItems(query)))
        return sections
    }

    // MARK: - Empty query

    private func emptyQuerySections(_ searchable: [ResultItem]) -> [ResultSection] {
        let byID = Dictionary(searchable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let suggestionIDs = environment.frecency.store.topIDs(limit: 8)
        let suggestions = suggestionIDs.compactMap { byID[$0] }.map(Self.asRow)
        let suggested = Set(suggestions.map(\.id))

        let commands = BuiltInCommands.all(environment: environment)
            .filter { !suggested.contains($0.id) && !$0.id.hasPrefix("window:") }
        var sections: [ResultSection] = []
        if let setup = setupItem() {
            sections.append(ResultSection(id: "setup", title: nil, items: [setup]))
        }
        sections.append(ResultSection(id: "suggestions", title: "Suggestions", items: suggestions))
        sections.append(ResultSection(id: "commands", title: "Commands", items: commands))
        for module in environment.modules.commandSections() {
            let items = module.items.filter { !suggested.contains($0.id) }.map(Self.asRow)
            if !items.isEmpty {
                sections.append(ResultSection(id: "module-\(module.id)", title: module.name, items: items))
            }
        }
        return sections
    }

    /// The empty launcher lists everything as compact rows; big live cards
    /// are kept for when you search for them ("cpu", "focus").
    private static func asRow(_ item: ResultItem) -> ResultItem {
        guard case .metric(let value, let caption, _, _) = item.style else { return item }
        var row = item
        row.style = .standard
        row.accessory = "\(caption) \(value)"
        return row
    }

    /// Shown only while a module is missing a permission it can't work without.
    private func setupItem() -> ResultItem? {
        let missing = environment.modules.missingRequiredPermissions()
        guard !missing.isEmpty else { return nil }
        let names = missing.map(\.title)
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return ResultItem(id: "setup:permissions", title: "Finish Setting Up XCast",
                          subtitle: "Allow \(list)", icon: .symbol("hand.raised.fill", .blue), accessory: "Setup",
                          actions: [ItemAction("Review Permissions", symbol: "arrow.right") { vm in
                              vm.close()
                              XCastHost.openPermissions()
                          }])
    }

    // MARK: - Items

    private func searchableItems() -> [ResultItem] {
        appItems() + BuiltInCommands.all(environment: environment) + environment.modules.commandItems()
            + scriptItems() + quickLinkItems()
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
                vm.environment.frecency.remove("app:\(app.path)")
                vm.showToast("Ranking reset")
                vm.refresh()
            })
            var keywords: [String] = []
            if let alternate = app.alternateName { keywords.append(alternate) }
            if let bundleID = app.bundleIdentifier, let last = bundleID.split(separator: ".").last { keywords.append(String(last)) }
            return ResultItem(id: "app:\(app.path)", title: app.name,
                              subtitle: isRunning ? "Running" : nil,
                              icon: .file(app.path), accessory: "Application",
                              keywords: keywords, actions: actions)
        }
    }

    private func scriptItems() -> [ResultItem] {
        environment.scripts.commands.map { script in
            let icon: ItemIcon = script.icon.map { $0.count <= 2 ? ItemIcon.text($0) : .symbol("terminal.fill", .gray) }
                ?? .symbol("terminal.fill", .gray)
            return ResultItem(id: "script:\(script.path)", title: script.title,
                              subtitle: script.packageName ?? "Script Command", icon: icon, accessory: "Script",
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
        var items: [ResultItem] = []
        for link in environment.quickLinks.searchLinks.prefix(3) {
            guard let url = link.url(for: query) else { continue }
            items.append(ResultItem(id: "fallback:\(link.id)", title: link.name, subtitle: "“\(query)”",
                                    icon: .symbol("magnifyingglass", .teal), accessory: "Quick Link",
                                    actions: [CommonActions.open(url), CommonActions.copy(url.absoluteString, title: "Copy URL")]))
        }
        let env = environment
        items.append(ResultItem(id: "fallback:files", title: "Search Files", subtitle: "“\(query)”",
                                icon: .symbol("doc.text.magnifyingglass", .blue), accessory: "Command",
                                actions: [ItemAction("Search Files", symbol: "arrow.right") { vm in
                                    let screen = FileSearchScreen(environment: env)
                                    vm.push(screen)
                                    vm.query = query
                                }]))
        items.append(ResultItem(id: "fallback:emoji", title: "Search Emoji", subtitle: "“\(query)”",
                                icon: .symbol("face.smiling.inverse", .yellow), accessory: "Command",
                                actions: [ItemAction("Search Emoji", symbol: "arrow.right") { vm in
                                    vm.push(EmojiScreen())
                                    vm.query = query
                                }]))
        return items
    }
}

/// Running a script command, including asking for arguments and confirmation.
enum ScriptRunnerFlow {
    static func start(_ script: ScriptCommand, environment: AppEnvironment, vm: LauncherViewModel) {
        if !script.arguments.isEmpty {
            askArguments(script, collected: [], environment: environment, vm: vm)
        } else if script.needsConfirmation {
            vm.push(ConfirmScreen(title: script.title, message: "Run “\(script.title)”?", confirmTitle: "Run Script",
                                  icon: .symbol("terminal.fill", .gray)) { vm in
                execute(script, arguments: [], environment: environment, vm: vm)
            })
        } else {
            execute(script, arguments: [], environment: environment, vm: vm)
        }
    }

    private static func askArguments(_ script: ScriptCommand, collected: [String],
                                     environment: AppEnvironment, vm: LauncherViewModel) {
        let index = collected.count
        guard index < script.arguments.count else {
            execute(script, arguments: collected, environment: environment, vm: vm)
            return
        }
        let argument = script.arguments[index]
        let isLast = index == script.arguments.count - 1
        let screen = ArgumentScreen(title: script.title, placeholder: argument.placeholder,
                                    icon: .symbol("terminal.fill", .gray),
                                    actionTitle: isLast ? "Run with" : "Next:",
                                    allowsEmpty: argument.isOptional) { value, vm in
            let next = collected + [value]
            if isLast {
                execute(script, arguments: next, environment: environment, vm: vm)
            } else {
                vm.pop()
                askArguments(script, collected: next, environment: environment, vm: vm)
            }
        }
        vm.push(screen)
    }

    private static func execute(_ script: ScriptCommand, arguments: [String],
                                environment: AppEnvironment, vm: LauncherViewModel) {
        switch script.mode {
        case .fullOutput:
            let output = TextOutputScreen(title: script.title, loading: true)
            if vm.isAtRoot { vm.push(output) } else { vm.replaceTop(with: output) }
            environment.scripts.run(script, arguments: arguments) { result in
                output.finish(with: result.output)
                if !result.succeeded { vm.showToast("Script exited with code \(result.status)", style: .failure) }
            }
        case .silent:
            vm.close()
            environment.scripts.run(script, arguments: arguments) { result in
                let line = ScriptCommandParser.lastLine(of: result.output)
                if !result.succeeded {
                    HUD.show(line ?? "Script failed", symbol: "exclamationmark.triangle.fill")
                } else if let line {
                    HUD.show(line)
                }
            }
        case .compact, .inline:
            if !vm.isAtRoot { vm.popToRoot() }
            vm.showToast("Running \(script.title)…", style: .info)
            environment.scripts.run(script, arguments: arguments) { result in
                let line = ScriptCommandParser.lastLine(of: result.output) ?? (result.succeeded ? "Done" : "Failed")
                if vm.controller?.isVisible == true {
                    vm.showToast(line, style: result.succeeded ? .success : .failure)
                } else {
                    HUD.show(line, symbol: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                }
            }
        }
    }
}
