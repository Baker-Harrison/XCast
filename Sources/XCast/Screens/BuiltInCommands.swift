import AppKit
import SwiftUI
import XCastCore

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
                    keywords: ["files", "find", "spotlight", "documents"],
                    actions: [ItemAction("Search Files", symbol: "arrow.right") { $0.push(FileSearchScreen(environment: env)) }]),
            command("search-snippets", "Snippets", subtitle: "Expand and manage text snippets", symbol: "text.quote", color: .purple,
                    keywords: ["snippets", "text", "expand", "template"],
                    actions: [ItemAction("Open Snippets", symbol: "arrow.right") { $0.push(SnippetsScreen(environment: env)) }]),
            command("search-quicklinks", "Quick Links", subtitle: "Open saved web searches and links", symbol: "link", color: .teal,
                    keywords: ["quick links", "bookmarks", "web"],
                    actions: [ItemAction("Open Quick Links", symbol: "arrow.right") { $0.push(QuickLinksScreen(environment: env)) }]),
            command("search-emoji", "Emoji & Symbols", subtitle: "Browse and paste emoji", symbol: "face.smiling.inverse", color: .yellow,
                    keywords: ["emoji", "smiley", "symbol"],
                    actions: [ItemAction("Open Emoji", symbol: "arrow.right") { $0.push(EmojiScreen()) }]),
        ]
    }

    private static func xcastCommands(_ env: AppEnvironment) -> [ResultItem] {
        [
            command("clipboard-history", "Clipboard History", symbol: "doc.on.clipboard.fill", color: .orange,
                    keywords: ["clipboard", "paste", "copy", "history"],
                    actions: [ItemAction("Open Clipboard History", symbol: "arrow.right") { $0.push(ClipboardScreen(environment: env)) }]),
            command("create-snippet", "Create Snippet", symbol: "plus.square.on.square", color: .purple,
                    keywords: ["snippets", "new snippet", "add"],
                    actions: [ItemAction("Create Snippet", symbol: "plus") { $0.openSettings(.snippets, selecting: env.snippets.add().id) }]),
            command("create-quicklink", "Create Quick Link", symbol: "link.badge.plus", color: .teal,
                    keywords: ["quick links", "new quicklink", "bookmark"],
                    actions: [ItemAction("Create Quick Link", symbol: "plus") { $0.openSettings(.quickLinks, selecting: env.quickLinks.add().id) }]),
            command("reload-scripts", "Reload Script Commands", symbol: "arrow.clockwise", color: .gray, keywords: ["scripts", "refresh"],
                    actions: [ItemAction("Reload", symbol: "arrow.clockwise") { env.scripts.reload(); $0.closeWithHUD("Reloaded Script Commands") }]),
            command("open-scripts-folder", "Open Script Commands Folder", symbol: "folder.fill", color: .gray, keywords: ["scripts"],
                    actions: [ItemAction("Open Folder", symbol: "folder") { env.scripts.prepareDirectory(); $0.open(env.scripts.directory) }]),
            command("settings", "XCast Settings", subtitle: "Preferences, modules and hotkeys", symbol: "gearshape.fill", color: .gray,
                    accessory: "⌘,", keywords: ["xcast", "preferences", "config", "hotkey"],
                    actions: [ItemAction("Open Settings", symbol: "gearshape") { $0.openSettings() }]),
            command("quit", "Quit XCast", symbol: "power", color: .red, keywords: ["xcast"],
                    actions: [ItemAction("Quit XCast", symbol: "power") { _ in NSApp.terminate(nil) }])
        ] + quickActions(environment: env)
    }

    private static func script(_ title: String, _ source: String, hud: String? = nil) -> (LauncherViewModel) -> Void {
        { vm in
            vm.close()
            ProcessRunner.appleScript(source) { output in
                if !output.succeeded { HUD.show("\(title) failed", symbol: "exclamationmark.triangle.fill") }
                else if let hud { HUD.show(hud) }
            }
        }
    }

    private static func confirmed(_ title: String, message: String, symbol: String, color: Color,
                                  action: @escaping (LauncherViewModel) -> Void) -> (LauncherViewModel) -> Void {
        { $0.push(ConfirmScreen(title: title, message: message, confirmTitle: title, icon: .symbol(symbol, color), onConfirm: action)) }
    }

    private static func systemCommands() -> [ResultItem] {
        func sys(_ id: String, _ title: String, _ symbol: String, _ color: Color = .gray, _ kw: [String] = [],
                 _ handler: @escaping (LauncherViewModel) -> Void) -> ResultItem {
            command(id, title, symbol: symbol, color: color, keywords: ["system"] + kw, actions: [ItemAction(title, symbol: symbol, handler: handler)])
        }
        let appleScripts: [(String, String, String, Color, [String], String, String?, String?)] = [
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
        var items = appleScripts.map { id, title, symbol, color, kw, src, hud, msg in
            let run = script(title, src, hud: hud)
            return sys(id, title, symbol, color, kw, msg.map { confirmed(title, message: $0, symbol: symbol, color: color, action: run) } ?? run)
        }
        items += [
            sys("sleep-displays", "Sleep Displays", "display", .indigo, ["screen off"]) {
                $0.close(); ProcessRunner.run(["/usr/bin/pmset", "displaysleepnow"]) { _ in }
            },
            sys("screen-saver", "Start Screen Saver", "sparkles.tv.fill", .teal) {
                $0.close(); ProcessRunner.run(["/usr/bin/open", "-a", "ScreenSaverEngine"]) { _ in }
            },
            sys("hide-all", "Hide All Apps", "eye.slash.fill", .gray, ["show desktop", "clean"]) { vm in
                vm.close()
                NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" }.forEach { $0.hide() }
            },
            sys("quit-all", "Quit All Apps", "xmark.octagon.fill", .red, ["close all"],
                confirmed("Quit All Apps", message: "Quit every open app?", symbol: "xmark.octagon.fill", color: .red) { vm in
                    vm.close()
                    NSWorkspace.shared.runningApplications.filter {
                        $0.activationPolicy == .regular && $0 != NSRunningApplication.current && $0.bundleIdentifier != "com.apple.finder"
                    }.forEach { $0.terminate() }
                    HUD.show("Quit All Apps")
                })
        ]
        return items
    }

    private static func utilityCommands() -> [ResultItem] {
        [
            command("generate-uuid", "Generate UUID", symbol: "number.square.fill", color: .green, keywords: ["utilities", "guid", "random id"],
                    actions: [
                        ItemAction("Copy UUID", symbol: "doc.on.doc") { $0.copy(UUID().uuidString, message: "Copied UUID") },
                        ItemAction("Paste UUID", symbol: "doc.on.clipboard") { $0.paste(UUID().uuidString) }
                    ]),
            command("copy-date", "Copy Current Date", symbol: "calendar", color: .green, keywords: ["utilities", "today", "timestamp", "time"],
                    actions: [
                        ItemAction("Copy ISO 8601 Timestamp", symbol: "doc.on.doc") { $0.copy(ISO8601DateFormatter().string(from: Date()), message: "Copied Timestamp") },
                        ItemAction("Copy Unix Timestamp", symbol: "number") { $0.copy(String(Int(Date().timeIntervalSince1970)), message: "Copied Unix Timestamp") }
                    ]),
            command("clear-clipboard", "Clear Clipboard History", symbol: "clear.fill", color: .orange, keywords: ["clipboard", "delete history"],
                    actions: [ItemAction("Clear History", symbol: "trash", isDestructive: true,
                                         handler: confirmed("Clear History", message: "Delete all unpinned clipboard entries?", symbol: "trash.fill", color: .red) {
                                             $0.environment.clipboard.clear()
                                             $0.closeWithHUD("Cleared Clipboard History")
                                         })])
        ]
    }
}
