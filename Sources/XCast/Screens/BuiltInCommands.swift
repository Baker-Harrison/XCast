import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCastCore
import XCastKit

@MainActor
enum CommonActions {
    static func copy(_ text: String, title: String = "Copy to Clipboard", shortcut: KeyShortcut? = .commandShift("c")) -> ItemAction {
        ItemAction(title, symbol: "doc.on.doc", shortcut: shortcut) { $0.copy(text) }
    }
    static func paste(_ text: String, title: String = "Paste to Active App") -> ItemAction {
        ItemAction(title, symbol: "doc.on.clipboard") { $0.paste(text) }
    }
    static func open(_ url: URL, title: String = "Open") -> ItemAction {
        ItemAction(title, symbol: "arrow.up.forward.app") { $0.open(url) }
    }
    static func revealInFinder(_ path: String) -> ItemAction {
        ItemAction("Show in Finder", symbol: "folder", shortcut: .commandShift("f")) {
            $0.close(); NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }
    static func copyPath(_ path: String) -> ItemAction {
        ItemAction("Copy Path", symbol: "link", shortcut: .commandShift(".")) { $0.copy(path, message: "Copied Path") }
    }
    static func openWith(_ path: String) -> ItemAction {
        ItemAction("Open With…", symbol: "square.and.arrow.up", shortcut: .commandShift("o")) { vm in
            vm.close(); NSApp.activate(ignoringOtherApps: true)
            if let app = FileDialogs.chooseFile(types: [.application], initial: URL(fileURLWithPath: "/Applications")) {
                NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }
    static func quickLook(_ path: String) -> ItemAction {
        ItemAction("Quick Look", symbol: "eye", shortcut: .command("y")) {
            $0.close(); ProcessRunner.run(["/usr/bin/qlmanage", "-p", path]) { _ in }
        }
    }
}

@MainActor
enum BuiltInCommands {
    static func all(environment: AppEnvironment) -> [ResultItem] {
        xcastCommands(environment) + systemCommands() + utilityCommands()
    }

    static func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String, color: Color,
                        accessory: String? = nil, keywords: [String] = [], actions: [ItemAction]) -> ResultItem {
        ResultItem(id: "cmd:\(id)", title: title, subtitle: subtitle, icon: .symbol(symbol, color),
                   accessory: accessory, keywords: keywords, actions: actions)
    }

    static func quickActions(environment env: AppEnvironment) -> [ResultItem] {
        [
            command("search-files", "Search Files", subtitle: "Find documents across your Mac", symbol: "doc.text.magnifyingglass", color: .blue,
                    keywords: ["files", "find", "spotlight", "documents"], actions: [ItemAction("Search Files", symbol: "arrow.right") { $0.push(FileSearchScreen(environment: env)) }]),
            command("search-snippets", "Snippets", subtitle: "Expand and manage text snippets", symbol: "text.quote", color: .purple,
                    keywords: ["snippets", "text", "expand", "template"], actions: [ItemAction("Open Snippets", symbol: "arrow.right") { $0.push(SnippetsScreen(environment: env)) }]),
            command("search-quicklinks", "Quick Links", subtitle: "Open saved web searches and links", symbol: "link", color: .teal,
                    keywords: ["quick links", "bookmarks", "web"], actions: [ItemAction("Open Quick Links", symbol: "arrow.right") { $0.push(QuickLinksScreen(environment: env)) }]),
            command("search-emoji", "Emoji & Symbols", subtitle: "Browse and paste emoji", symbol: "face.smiling.inverse", color: .yellow,
                    keywords: ["emoji", "smiley", "symbol"], actions: [ItemAction("Open Emoji", symbol: "arrow.right") { $0.push(EmojiScreen()) }]),
        ]
    }

    private static func xcastCommands(_ env: AppEnvironment) -> [ResultItem] {
        [
            command("clipboard-history", "Clipboard History", symbol: "doc.on.clipboard.fill", color: .orange,
                    keywords: ["clipboard", "paste", "copy", "history"], actions: [ItemAction("Open Clipboard History", symbol: "arrow.right") { $0.push(ClipboardScreen(environment: env)) }]),
            command("create-snippet", "Create Snippet", symbol: "plus.square.on.square", color: .purple,
                    keywords: ["snippets", "new snippet", "add"], actions: [ItemAction("Create Snippet", symbol: "plus") { $0.openSettings(.snippets, selecting: env.snippets.add().id) }]),
            command("create-quicklink", "Create Quick Link", symbol: "link.badge.plus", color: .teal,
                    keywords: ["quick links", "new quicklink", "bookmark"], actions: [ItemAction("Create Quick Link", symbol: "plus") { $0.openSettings(.quickLinks, selecting: env.quickLinks.add().id) }]),
            command("reload-scripts", "Reload Script Commands", symbol: "arrow.clockwise", color: .gray, keywords: ["scripts", "refresh"],
                    actions: [ItemAction("Reload", symbol: "arrow.clockwise") { env.scripts.reload(); $0.closeWithHUD("Reloaded Script Commands") }]),
            command("open-scripts-folder", "Open Script Commands Folder", symbol: "folder.fill", color: .gray, keywords: ["scripts"],
                    actions: [ItemAction("Open Folder", symbol: "folder") { env.scripts.prepareDirectory(); $0.open(env.scripts.directory) }]),
            command("settings", "XCast Settings", subtitle: "Preferences, modules and hotkeys", symbol: "gearshape.fill", color: .gray,
                    keywords: ["xcast", "preferences", "config", "hotkey"], actions: [ItemAction("Open Settings", symbol: "gearshape") { $0.openSettings() }]),
            command("quit", "Quit XCast", symbol: "power", color: .red, keywords: ["xcast"], actions: [ItemAction("Quit XCast", symbol: "power") { _ in NSApp.terminate(nil) }])
        ] + quickActions(environment: env)
    }

    private static func confirmed(_ title: String, _ message: String, _ symbol: String, _ color: Color,
                                  _ action: @escaping (LauncherViewModel) -> Void) -> (LauncherViewModel) -> Void {
        { $0.push(ConfirmScreen(title: title, message: message, confirmTitle: title, icon: .symbol(symbol, color), onConfirm: action)) }
    }

    private static func systemCommands() -> [ResultItem] {
        func sys(_ id: String, _ title: String, _ sym: String, _ color: Color = .gray, _ kw: [String] = [],
                 _ run: @escaping (LauncherViewModel) -> Void) -> ResultItem {
            command(id, title, symbol: sym, color: color, keywords: ["system"] + kw, actions: [ItemAction(title, symbol: sym, handler: run)])
        }
        let scripts: [(String, String, String, Color, [String], String, String?, String?)] = [
            ("lock-screen", "Lock Screen", "lock.fill", .indigo, ["lock"], "tell application \"System Events\" to keystroke \"q\" using {command down, control down}", nil, nil),
            ("sleep", "Sleep", "moon.fill", .indigo, [], "tell application \"System Events\" to sleep", nil, nil),
            ("restart", "Restart", "arrow.clockwise.circle.fill", .orange, ["reboot"], "tell application \"System Events\" to restart", nil, "Restart your Mac?"),
            ("shut-down", "Shut Down", "power.circle.fill", .red, ["power off", "shutdown"], "tell application \"System Events\" to shut down", nil, "Shut down your Mac?"),
            ("log-out", "Log Out", "rectangle.portrait.and.arrow.right.fill", .red, ["sign out"], "tell application \"System Events\" to log out", nil, "Log out of your account?"),
            ("empty-trash", "Empty Trash", "trash.fill", .red, ["bin", "delete"], "tell application \"Finder\" to empty trash", "Emptied Trash", "Permanently erase the items in the Trash?"),
            ("toggle-appearance", "Toggle System Appearance", "circle.lefthalf.filled", .black, ["dark mode", "light mode", "theme"], "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode", nil, nil),
            ("toggle-mute", "Toggle Mute", "speaker.slash.fill", .pink, ["sound", "audio", "volume"], "set volume output muted not (output muted of (get volume settings))", "Toggled Mute", nil),
            ("volume-up", "Volume Up", "speaker.wave.3.fill", .pink, ["louder", "sound"], "set volume output volume ((output volume of (get volume settings)) + 10)", "Volume Up", nil),
            ("volume-down", "Volume Down", "speaker.wave.1.fill", .pink, ["quieter", "sound"], "set volume output volume ((output volume of (get volume settings)) - 10)", "Volume Down", nil),
            ("eject-all", "Eject All Disks", "eject.fill", .gray, ["unmount", "drives"], "tell application \"Finder\" to eject (every disk whose ejectable is true)", "Ejected All Disks", nil),
        ]
        return scripts.map { id, title, sym, color, kw, src, hud, msg in
            let run: (LauncherViewModel) -> Void = { vm in
                vm.close()
                ProcessRunner.appleScript(src) { out in
                    if !out.succeeded { HUD.show("\(title) failed", symbol: "exclamationmark.triangle.fill") }
                    else if let hud { HUD.show(hud) }
                }
            }
            return sys(id, title, sym, color, kw, msg.map { confirmed(title, $0, sym, color, run) } ?? run)
        } + [
            sys("sleep-displays", "Sleep Displays", "display", .indigo, ["screen off"]) { $0.close(); ProcessRunner.run(["/usr/bin/pmset", "displaysleepnow"]) { _ in } },
            sys("screen-saver", "Start Screen Saver", "sparkles.tv.fill", .teal) { $0.close(); ProcessRunner.run(["/usr/bin/open", "-a", "ScreenSaverEngine"]) { _ in } },
            sys("hide-all", "Hide All Apps", "eye.slash.fill", .gray, ["show desktop", "clean"]) {
                $0.close(); NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" }.forEach { $0.hide() }
            },
            sys("quit-all", "Quit All Apps", "xmark.octagon.fill", .red, ["close all"],
                confirmed("Quit All Apps", "Quit every open app?", "xmark.octagon.fill", .red) {
                    $0.close()
                    NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != NSRunningApplication.current && $0.bundleIdentifier != "com.apple.finder" }.forEach { $0.terminate() }
                    HUD.show("Quit All Apps")
                })
        ]
    }

    private static func utilityCommands() -> [ResultItem] {
        [
            command("generate-uuid", "Generate UUID", symbol: "number.square.fill", color: .green, keywords: ["utilities", "guid", "random id"], actions: [
                ItemAction("Copy UUID", symbol: "doc.on.doc") { $0.copy(UUID().uuidString, message: "Copied UUID") },
                ItemAction("Paste UUID", symbol: "doc.on.clipboard") { $0.paste(UUID().uuidString) }
            ]),
            command("copy-date", "Copy Current Date", symbol: "calendar", color: .green, keywords: ["utilities", "today", "timestamp", "time"], actions: [
                ItemAction("Copy ISO 8601 Timestamp", symbol: "doc.on.doc") { $0.copy(ISO8601DateFormatter().string(from: Date()), message: "Copied Timestamp") },
                ItemAction("Copy Unix Timestamp", symbol: "number") { $0.copy(String(Int(Date().timeIntervalSince1970)), message: "Copied Unix Timestamp") }
            ]),
            command("clear-clipboard", "Clear Clipboard History", symbol: "clear.fill", color: .orange, keywords: ["clipboard", "delete history"], actions: [
                ItemAction("Clear History", symbol: "trash", isDestructive: true,
                           handler: confirmed("Clear History", "Delete all unpinned clipboard entries?", "trash.fill", .red) {
                               $0.environment.clipboard.clear(); $0.closeWithHUD("Cleared Clipboard History")
                           })
            ])
        ]
    }
}

@MainActor
enum ScriptRunnerFlow {
    static func start(_ script: ScriptCommand, environment: AppEnvironment, vm: LauncherViewModel) {
        if script.arguments.isEmpty { confirmAndExecute(script, arguments: [], environment: environment, vm: vm) }
        else { askArguments(script, collected: [], environment: environment, vm: vm) }
    }

    private static func confirmAndExecute(_ script: ScriptCommand, arguments: [String], environment: AppEnvironment, vm: LauncherViewModel) {
        guard script.needsConfirmation else { execute(script, arguments: arguments, environment: environment, vm: vm); return }
        let confirm = ConfirmScreen(title: script.title, message: "Run “\(script.title)”?", confirmTitle: "Run Script", icon: .symbol("terminal.fill", .gray)) {
            execute(script, arguments: arguments, environment: environment, vm: $0)
        }
        vm.isAtRoot ? vm.push(confirm) : vm.replaceTop(with: confirm)
    }

    private static func askArguments(_ script: ScriptCommand, collected: [String], environment: AppEnvironment, vm: LauncherViewModel) {
        let index = collected.count
        guard index < script.arguments.count else { confirmAndExecute(script, arguments: collected, environment: environment, vm: vm); return }
        let arg = script.arguments[index], isLast = index == script.arguments.count - 1
        vm.push(ArgumentScreen(title: script.title, placeholder: arg.placeholder, icon: .symbol("terminal.fill", .gray),
                               actionTitle: isLast ? "Run with" : "Next:", allowsEmpty: arg.isOptional) { value, vm in
            let next = collected + [value]
            if isLast { confirmAndExecute(script, arguments: next, environment: environment, vm: vm) }
            else { vm.pop(); askArguments(script, collected: next, environment: environment, vm: vm) }
        })
    }

    private static func execute(_ script: ScriptCommand, arguments: [String], environment: AppEnvironment, vm: LauncherViewModel) {
        switch script.mode {
        case .fullOutput:
            let output = TextOutputScreen(title: script.title, loading: true)
            vm.isAtRoot ? vm.push(output) : vm.replaceTop(with: output)
            environment.scripts.run(script, arguments: arguments) { r in
                output.finish(with: r.output)
                if !r.succeeded { vm.showToast(r.failureSummary, style: .failure) }
            }
        case .silent:
            vm.close()
            environment.scripts.run(script, arguments: arguments) { r in
                let line = ScriptCommandParser.lastLine(of: r.output)
                if !r.succeeded { HUD.show(r.timedOut ? r.failureSummary : (line ?? "Script failed"), symbol: "exclamationmark.triangle.fill") }
                else if let line { HUD.show(line) }
            }
        case .compact, .inline:
            if !vm.isAtRoot { vm.popToRoot() }
            vm.showToast("Running \(script.title)…", style: .info)
            environment.scripts.run(script, arguments: arguments) { r in
                let line = r.timedOut ? r.failureSummary : (ScriptCommandParser.lastLine(of: r.output) ?? (r.succeeded ? "Done" : "Failed"))
                if vm.controller?.isVisible == true { vm.showToast(line, style: r.succeeded ? .success : .failure) }
                else { HUD.show(line, symbol: r.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill") }
            }
        }
    }
}
