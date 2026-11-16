import AppKit
import SwiftUI
import XCastCore

/// The commands XCast ships with.
@MainActor
enum BuiltInCommands {

    static func all(environment: AppEnvironment) -> [ResultItem] {
        xcastCommands(environment) + systemCommands()
            + windowCommands(snappingModuleOn: environment.modules.enabledIDs.contains("windows")) + utilityCommands()
    }

    // MARK: - XCast

    private static func command(_ id: String, _ title: String, subtitle: String, symbol: String, color: Color,
                                keywords: [String] = [], actions: [ItemAction]) -> ResultItem {
        ResultItem(id: "cmd:\(id)", title: title, subtitle: subtitle, icon: .symbol(symbol, color),
                   accessory: "Command", keywords: keywords, actions: actions)
    }

    private static func xcastCommands(_ env: AppEnvironment) -> [ResultItem] {
        [
            command("clipboard-history", "Clipboard History", subtitle: "Clipboard", symbol: "doc.on.clipboard.fill",
                    color: .orange, keywords: ["paste", "copy", "history"],
                    actions: [ItemAction("Open Clipboard History", symbol: "arrow.right") { vm in
                        vm.push(ClipboardScreen(environment: env))
                    }]),
            command("search-snippets", "Search Snippets", subtitle: "Snippets", symbol: "text.quote",
                    color: .purple, keywords: ["text", "expand", "template"],
                    actions: [ItemAction("Search Snippets", symbol: "arrow.right") { vm in
                        vm.push(SnippetsScreen(environment: env))
                    }]),
            command("create-snippet", "Create Snippet", subtitle: "Snippets", symbol: "plus.square.on.square",
                    color: .purple, keywords: ["new snippet", "add"],
                    actions: [ItemAction("Create Snippet", symbol: "plus") { vm in
                        env.snippets.add()
                        vm.openSettings(.snippets)
                    }]),
            command("search-emoji", "Search Emoji & Symbols", subtitle: "Emoji", symbol: "face.smiling.inverse",
                    color: .yellow, keywords: ["emoji", "smiley", "symbol"],
                    actions: [ItemAction("Search Emoji", symbol: "arrow.right") { vm in
                        vm.push(EmojiScreen())
                    }]),
            command("search-files", "Search Files", subtitle: "Files", symbol: "doc.text.magnifyingglass",
                    color: .blue, keywords: ["find", "spotlight", "documents"],
                    actions: [ItemAction("Search Files", symbol: "arrow.right") { vm in
                        vm.push(FileSearchScreen(environment: env))
                    }]),
            command("search-quicklinks", "Search Quick Links", subtitle: "Quick Links", symbol: "link",
                    color: .teal, keywords: ["bookmarks", "web"],
                    actions: [ItemAction("Search Quick Links", symbol: "arrow.right") { vm in
                        vm.push(QuickLinksScreen(environment: env))
                    }]),
            command("create-quicklink", "Create Quick Link", subtitle: "Quick Links", symbol: "link.badge.plus",
                    color: .teal, keywords: ["new quicklink", "bookmark"],
                    actions: [ItemAction("Create Quick Link", symbol: "plus") { vm in
                        env.quickLinks.add()
                        vm.openSettings(.quickLinks)
                    }]),
            command("reload-scripts", "Reload Script Commands", subtitle: "Script Commands", symbol: "arrow.clockwise",
                    color: .gray, keywords: ["refresh"],
                    actions: [ItemAction("Reload", symbol: "arrow.clockwise") { vm in
                        env.scripts.reload()
                        vm.closeWithHUD("Reloaded Script Commands")
                    }]),
            command("open-scripts-folder", "Open Script Commands Folder", subtitle: "Script Commands", symbol: "folder.fill",
                    color: .gray, actions: [ItemAction("Open Folder", symbol: "folder") { vm in
                        env.scripts.prepareDirectory()
                        vm.open(env.scripts.directory)
                    }]),
            command("settings", "XCast Settings", subtitle: "XCast", symbol: "gearshape.fill", color: .gray,
                    keywords: ["preferences", "config", "hotkey"],
                    actions: [ItemAction("Open Settings", symbol: "gearshape") { vm in vm.openSettings() }]),
            command("quit", "Quit XCast", subtitle: "XCast", symbol: "power", color: .red,
                    actions: [ItemAction("Quit XCast", symbol: "power") { _ in NSApp.terminate(nil) }])
        ]
    }

    // MARK: - System

    private static func script(_ title: String, _ source: String, hud: String? = nil) -> (LauncherViewModel) -> Void {
        { vm in
            vm.close()
            ProcessRunner.appleScript(source) { output in
                if !output.succeeded {
                    HUD.show("\(title) failed", symbol: "exclamationmark.triangle.fill")
                } else if let hud {
                    HUD.show(hud)
                }
            }
        }
    }

    private static func confirmed(_ title: String, message: String, symbol: String, color: Color,
                                  action: @escaping (LauncherViewModel) -> Void) -> (LauncherViewModel) -> Void {
        { vm in
            vm.push(ConfirmScreen(title: title, message: message, confirmTitle: title,
                                  icon: .symbol(symbol, color), onConfirm: action))
        }
    }

    private static func systemCommands() -> [ResultItem] {
        func system(_ id: String, _ title: String, symbol: String, color: Color = .gray, keywords: [String] = [],
                    handler: @escaping (LauncherViewModel) -> Void) -> ResultItem {
            command(id, title, subtitle: "System", symbol: symbol, color: color, keywords: keywords,
                    actions: [ItemAction(title, symbol: symbol, handler: handler)])
        }
        return [
            system("lock-screen", "Lock Screen", symbol: "lock.fill", color: .indigo, keywords: ["lock"],
                   handler: script("Lock Screen",
                                   "tell application \"System Events\" to keystroke \"q\" using {command down, control down}")),
            system("sleep", "Sleep", symbol: "moon.fill", color: .indigo,
                   handler: script("Sleep", "tell application \"System Events\" to sleep")),
            system("sleep-displays", "Sleep Displays", symbol: "display", color: .indigo, keywords: ["screen off"],
                   handler: { vm in
                       vm.close()
                       ProcessRunner.run(["/usr/bin/pmset", "displaysleepnow"]) { _ in }
                   }),
            system("restart", "Restart", symbol: "arrow.clockwise.circle.fill", color: .orange, keywords: ["reboot"],
                   handler: confirmed("Restart", message: "Restart your Mac?", symbol: "arrow.clockwise.circle.fill", color: .orange,
                                      action: script("Restart", "tell application \"System Events\" to restart"))),
            system("shut-down", "Shut Down", symbol: "power.circle.fill", color: .red, keywords: ["power off", "shutdown"],
                   handler: confirmed("Shut Down", message: "Shut down your Mac?", symbol: "power.circle.fill", color: .red,
                                      action: script("Shut Down", "tell application \"System Events\" to shut down"))),
            system("log-out", "Log Out", symbol: "rectangle.portrait.and.arrow.right.fill", color: .red, keywords: ["sign out"],
                   handler: confirmed("Log Out", message: "Log out of your account?", symbol: "rectangle.portrait.and.arrow.right.fill",
                                      color: .red, action: script("Log Out", "tell application \"System Events\" to log out"))),
            system("empty-trash", "Empty Trash", symbol: "trash.fill", color: .red, keywords: ["bin", "delete"],
                   handler: confirmed("Empty Trash", message: "Permanently erase the items in the Trash?", symbol: "trash.fill",
                                      color: .red, action: script("Empty Trash", "tell application \"Finder\" to empty trash",
                                                                  hud: "Emptied Trash"))),
            system("toggle-appearance", "Toggle System Appearance", symbol: "circle.lefthalf.filled", color: .black,
                   keywords: ["dark mode", "light mode", "theme"],
                   handler: script("Toggle Appearance",
                                   "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")),
            system("toggle-mute", "Toggle Mute", symbol: "speaker.slash.fill", color: .pink, keywords: ["sound", "audio", "volume"],
                   handler: script("Toggle Mute", "set volume output muted not (output muted of (get volume settings))",
                                   hud: "Toggled Mute")),
            system("volume-up", "Volume Up", symbol: "speaker.wave.3.fill", color: .pink, keywords: ["louder", "sound"],
                   handler: script("Volume Up",
                                   "set volume output volume ((output volume of (get volume settings)) + 10)", hud: "Volume Up")),
            system("volume-down", "Volume Down", symbol: "speaker.wave.1.fill", color: .pink, keywords: ["quieter", "sound"],
                   handler: script("Volume Down",
                                   "set volume output volume ((output volume of (get volume settings)) - 10)", hud: "Volume Down")),
            system("eject-all", "Eject All Disks", symbol: "eject.fill", color: .gray, keywords: ["unmount", "drives"],
                   handler: script("Eject", "tell application \"Finder\" to eject (every disk whose ejectable is true)",
                                   hud: "Ejected All Disks")),
            system("screen-saver", "Start Screen Saver", symbol: "sparkles.tv.fill", color: .teal,
                   handler: { vm in
                       vm.close()
                       ProcessRunner.run(["/usr/bin/open", "-a", "ScreenSaverEngine"]) { _ in }
                   }),
            system("hide-all", "Hide All Apps", symbol: "eye.slash.fill", color: .gray, keywords: ["show desktop", "clean"],
                   handler: { vm in
                       vm.close()
                       for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular
                           && app.bundleIdentifier != "com.apple.finder" {
                           app.hide()
                       }
                   }),
            system("quit-all", "Quit All Apps", symbol: "xmark.octagon.fill", color: .red, keywords: ["close all"],
                   handler: confirmed("Quit All Apps", message: "Quit every open app?", symbol: "xmark.octagon.fill", color: .red,
                                      action: { vm in
                                          vm.close()
                                          for app in NSWorkspace.shared.runningApplications
                                          where app.activationPolicy == .regular
                                              && app != NSRunningApplication.current
                                              && app.bundleIdentifier != "com.apple.finder" {
                                              app.terminate()
                                          }
                                          HUD.show("Quit All Apps")
                                      }))
        ]
    }

    // MARK: - Window management

    /// Window Snapping provides halves, quarters, thirds, maximize, center and displays.
    /// While it's on, XCast only adds the layouts it doesn't have, styled to match.
    private static let snappingExtras: Set<WindowPosition> = [.almostMaximize, .maximizeHeight, .reasonableSize]

    private static func windowCommands(snappingModuleOn: Bool) -> [ResultItem] {
        let positions = WindowPosition.allCases.filter { !snappingModuleOn || snappingExtras.contains($0) }
        var items = positions.map { position -> ResultItem in
            ResultItem(id: "window:\(position.rawValue)", title: position.title,
                       subtitle: snappingModuleOn ? "Window Snapping" : "Window Management",
                       icon: .symbol(position.symbolName, snappingModuleOn ? .cyan : .blue),
                       accessory: snappingModuleOn ? "Window Snapping" : "Command",
                       keywords: ["window", "resize", "move", "snap"],
                       actions: [ItemAction(position.title, symbol: position.symbolName) { vm in
                           let target = vm.previousApp
                           vm.close()
                           handleWindowResult(WindowManager.apply(position, to: target))
                       }])
        }
        guard !snappingModuleOn else { return items }
        items.append(ResultItem(id: "window:next-display", title: "Next Display", subtitle: "Window Management",
                                icon: .symbol("rectangle.on.rectangle", .blue), accessory: "Command",
                                keywords: ["window", "monitor", "screen", "move"],
                                actions: [ItemAction("Move to Next Display", symbol: "rectangle.on.rectangle") { vm in
                                    let target = vm.previousApp
                                    vm.close()
                                    handleWindowResult(WindowManager.moveToNextDisplay(target))
                                }]))
        return items
    }

    private static func handleWindowResult(_ result: Result<Void, WindowManager.Failure>) {
        switch result {
        case .success:
            break
        case .failure(.noPermission):
            HUD.show("Grant Accessibility access to manage windows", symbol: "exclamationmark.triangle.fill")
        case .failure(.noWindow):
            HUD.show("No window to manage", symbol: "exclamationmark.triangle.fill")
        case .failure(.cannotMove):
            HUD.show("This window can't be moved", symbol: "exclamationmark.triangle.fill")
        }
    }

    // MARK: - Utilities

    private static func utilityCommands() -> [ResultItem] {
        [
            command("generate-uuid", "Generate UUID", subtitle: "Utilities", symbol: "number.square.fill", color: .green,
                    keywords: ["guid", "random id"],
                    actions: [
                        ItemAction("Copy UUID", symbol: "doc.on.doc") { vm in
                            vm.copy(UUID().uuidString, message: "Copied UUID")
                        },
                        ItemAction("Paste UUID", symbol: "doc.on.clipboard") { vm in vm.paste(UUID().uuidString) }
                    ]),
            command("copy-date", "Copy Current Date", subtitle: "Utilities", symbol: "calendar", color: .green,
                    keywords: ["today", "timestamp", "time"],
                    actions: [
                        ItemAction("Copy ISO 8601 Timestamp", symbol: "doc.on.doc") { vm in
                            vm.copy(ISO8601DateFormatter().string(from: Date()), message: "Copied Timestamp")
                        },
                        ItemAction("Copy Unix Timestamp", symbol: "number") { vm in
                            vm.copy(String(Int(Date().timeIntervalSince1970)), message: "Copied Unix Timestamp")
                        }
                    ]),
            command("clear-clipboard", "Clear Clipboard History", subtitle: "Clipboard", symbol: "clear.fill", color: .orange,
                    keywords: ["delete history"],
                    actions: [ItemAction("Clear History", symbol: "trash", isDestructive: true,
                                         handler: confirmed("Clear History", message: "Delete all unpinned clipboard entries?",
                                                            symbol: "trash.fill", color: .red) { vm in
                                             AppEnvironment.shared.clipboard.clear()
                                             vm.closeWithHUD("Cleared Clipboard History")
                                         })])
        ]
    }
}
