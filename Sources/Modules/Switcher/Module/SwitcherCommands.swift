import AppKit
import XCastKit

extension SwitcherModule {
    private static let keywords = ["alttab", "alt tab", "alt-tab", "switcher", "windows", "window", "switch", "focus",
                                   "spaces", "cmd tab", "command tab", "expose", "mission control"]

    public func commands() -> [ModuleCommand] {
        var list: [ModuleCommand] = []
        let count = coreStarted ? windows.launcherWindows().count : 0
        list.append(ModuleCommand(id: "switch", title: "Switch to Window",
                                  subtitle: coreStarted ? "\(count) window\(count == 1 ? "" : "s") across all Spaces" : "Needs Accessibility access",
                                  icon: .symbol("macwindow.on.rectangle", color), keywords: Self.keywords + ["find", "search", "go to"],
                                  action: .list(title: "Switch to Window", placeholder: "Search windows…") { [weak self] in
            self?.windowCommands() ?? []
        }))
        list.append(command("show", "Show Window Switcher", subtitle: shortcutHint, symbol: "rectangle.grid.2x2",
                            keywords: Self.keywords + ["thumbnails", "show"]) { [weak self] in
            self?.showSwitcherSoon(after: 0.15)
            return nil
        })
        list.append(command("settings", "Window Switcher Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "shortcuts", "exceptions"]) { [weak self] in
            guard let self else { return nil }
            self.context.host.openSettings(self.id)
            return nil
        })
        return list
    }

    public func results(for query: String) -> [ModuleCommand] {
        guard coreStarted, query.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        let windows = self.windows.launcherWindows()
        let candidates = windows.map { WindowSearch.Candidate(title: $0.title, appName: $0.app.name) }
        return WindowSearch.rank(query, candidates, limit: 4).map { windowCommand(windows[$0], prefix: "result") }
    }

    private var shortcutHint: String? {
        guard let first = prefs.value.firstActiveShortcut else { return nil }
        return "Or hold \(KeyCombo.modifierSymbols(first.holdFlags)) and press \(first.nextKey.display)"
    }

    private func windowCommands() -> [ModuleCommand] {
        guard coreStarted else {
            return [command("grant", "Allow Accessibility Access", subtitle: "Window Switcher needs it to see and focus windows",
                            symbol: "exclamationmark.triangle.fill") { [weak self] in
                self?.context.host.openPermissions()
                return nil
            }]
        }
        self.windows.refreshForShow()
        var windows = self.windows.launcherWindows()
        if let current = self.windows.frontmostWindow, let i = windows.firstIndex(where: { $0 === current }), windows.count > 1 {
            windows.append(windows.remove(at: i))
        }
        return windows.map { windowCommand($0, prefix: "win") }
    }

    private func windowCommand(_ w: Window, prefix: String) -> ModuleCommand {
        let title = w.title.isEmpty ? w.app.name : w.title
        var status: [String] = []
        if w.isMinimized { status.append("Minimized") }
        if w.app.isHidden { status.append("Hidden") }
        if w.isFullscreen { status.append("Full Screen") }
        if let n = w.spaceNumber, !w.app.spaces.isSingleSpace { status.append("Space \(n)") }
        let appName = w.app.name
        let wid = w.windowId
        let manager = self.windows
        func live() -> Window? { manager.windows[wid] }
        return ModuleCommand(
            id: "\(prefix)-\(wid)", title: title, subtitle: appName,
            icon: .fileIcon(w.app.runningApp.bundleURL?.path, fallback: "macwindow", color),
            keywords: [appName, w.app.bundleId ?? ""].filter { !$0.isEmpty },
            action: .run {
                guard let w = live() else { return "That window is gone" }
                manager.markFocused(w)
                w.focus()
                return nil
            })
            .accessory(status.isEmpty ? "Window" : status.joined(separator: " · "))
            .extraActions([
                ModuleAction("Close Window", symbol: "xmark.square") {
                    guard let w = live() else { return nil }
                    w.close()
                    return "Closed “\(title)”"
                },
                ModuleAction("Minimize Window", symbol: "minus.square") {
                    guard let w = live() else { return nil }
                    w.toggleMinimize()
                    return w.isMinimized ? "Minimized “\(title)”" : "Restored “\(title)”"
                },
                ModuleAction("Hide \(appName)", symbol: "eye.slash") {
                    live()?.toggleHideApp()
                    return nil
                },
                ModuleAction("Quit \(appName)", symbol: "power") {
                    guard let w = live() else { return nil }
                    if w.app.bundleId == "com.apple.finder" { return "Finder can’t be quit" }
                    w.quitApp()
                    return "Quit \(appName)"
                },
            ])
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

}
