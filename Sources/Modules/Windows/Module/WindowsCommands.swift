import AppKit
import XCastCore
import XCastKit

extension WindowsModule {
    private static let keywords = ["window", "snap", "magnet", "resize", "move", "tile", "layout", "arrange"]

    private func launcherEntries() -> [Command] { store.value.launcherCommands }

    private static let extraLayouts: [WindowPosition] = [.almostMaximize, .maximizeHeight, .reasonableSize]

    public func commands() -> [ModuleCommand] {
        var list = launcherEntries().map(snapCommand)
        list += Self.extraLayouts.map(layoutCommand)

        list.append(ModuleCommand(id: "commands", title: "Window Snapping Commands", subtitle: "Every layout, with its shortcut",
                                  icon: .symbol(symbol, color), keywords: Self.keywords + ["list", "shortcuts", "grid"],
                                  action: .list(title: "Window Snapping", placeholder: "Search commands…") { [weak self] in
            guard let self else { return [] }
            return self.launcherEntries().map { self.snapCommand($0).detail(self.detail(for: $0)) }
        }))

        let dragOn = store.snapWindows
        list.append(command("toggle-drag", dragOn ? "Turn Off Drag to Snap" : "Turn On Drag to Snap",
                            symbol: dragOn ? "hand.raised.slash.fill" : "hand.draw.fill",
                            keywords: Self.keywords + ["drag", "mouse", "edge"]) { [store] in
            store.snapWindows.toggle()
            return store.snapWindows ? "Drag to snap is on" : "Drag to snap is off"
        })
        let greenOn = store.showGreenButtonMenu
        list.append(command("toggle-green", greenOn ? "Turn Off Green Button Menu" : "Turn On Green Button Menu",
                            symbol: "circle.fill", keywords: Self.keywords + ["green", "zoom", "traffic", "popover", "hover"]) { [store] in
            store.showGreenButtonMenu.toggle()
            return store.showGreenButtonMenu ? "Green button menu is on" : "Green button menu is off"
        })
        if let app = context.host.previousApp(), let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier {
            let appName = app.localizedName ?? bundleID
            let ignored = store.ignoredApps.contains(bundleID)
            list.append(ModuleCommand(id: "ignore-app",
                                      title: ignored ? "Stop Ignoring \(appName) in Window Snapping" : "Ignore \(appName) in Window Snapping",
                                      subtitle: ignored ? "Its windows can be snapped again" : "Its windows won’t snap or respond to shortcuts",
                                      icon: .fileIcon(app.bundleURL?.path, fallback: ignored ? "eye.fill" : "eye.slash.fill", color),
                                      keywords: Self.keywords + ["ignore", "exclude", "app"],
                                      action: .run { [store] in
                store.toggleIgnored(bundleID)
                return store.isIgnored(bundleID) ? "Ignoring \(appName)" : "No longer ignoring \(appName)"
            }))
        }
        list.append(command("settings", "Window Snapping Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "shortcuts", "commands"]) { [weak self] in
            self?.showSettings()
            return nil
        })
        return list
    }

    private func snapCommand(_ c: Command) -> ModuleCommand {
        let stableID = c.stableID
        var extras: [ModuleAction] = []
        if let sc = c.shortcut {
            let on = c.shortcutEnabled
            extras.append(ModuleAction(on ? "Turn Off Shortcut \(sc.displayString)" : "Turn On Shortcut \(sc.displayString)",
                                       symbol: "keyboard") { [store] in
                store.update(stableID) { $0.shortcutEnabled = !on }
                return on ? "Shortcut off" : "Shortcut on"
            })
        }
        let inMenu = c.inMenuBar
        extras.append(ModuleAction(inMenu ? "Hide from Menu Bar Menu" : "Show in Menu Bar Menu", symbol: "menubar.rectangle") { [store] in
            store.update(stableID) { $0.inMenuBar = !inMenu }
            return nil
        })
        extras.append(ModuleAction("Edit Commands and Shortcuts", symbol: "slider.horizontal.3") { [weak self] in
            self?.showSettings()
            return nil
        })
        return ModuleCommand(id: "cmd-\(stableID)", title: Self.launcherTitle(c), subtitle: "Window Snapping",
                             icon: .symbol(Self.symbol(for: c), color), keywords: Self.keywords + Self.extraKeywords(c),
                             action: .run { [weak self] in self?.run(stableID) })
            .accessory(c.shortcutEnabled ? c.shortcut?.displayString : nil)
            .extraActions(extras)
    }

    private func layoutCommand(_ position: WindowPosition) -> ModuleCommand {
        ModuleCommand(id: "layout-\(position.rawValue)", title: position.title, subtitle: "Window Snapping",
                      icon: .symbol(position.symbolName, color),
                      keywords: Self.keywords + ["resize", "move", position.title.lowercased()],
                      action: .run { [weak self] in self?.runLayout(position) })
    }

    func showSettings() { context.host.openSettings(id) }

    func runLayout(_ position: WindowPosition) -> String? {
        guard context.isGranted(.accessibility) else {
            context.host.openPermissions()
            return SnapFailure.noPermission.message
        }
        guard let app = context.host.previousApp(), app.bundleIdentifier != Bundle.main.bundleIdentifier,
            let w = engine.focusedWindow(of: app) else { return SnapFailure.noWindow.message }
        return engine.place(position, on: w)?.message
    }

    func run(_ stableID: String) -> String? {
        guard context.isGranted(.accessibility) else {
            context.host.openPermissions()
            return SnapFailure.noPermission.message
        }
        guard let app = context.host.previousApp(), app.bundleIdentifier != Bundle.main.bundleIdentifier,
            let w = engine.focusedWindow(of: app), let f = w.frame else { return SnapFailure.noWindow.message }
        let axis = WindowEngine.axis(of: engine.screen(containing: f))
        guard let cmd = store.command(stableID, axis: axis) else {
            let other: Axis = axis == .horizontal ? .vertical : .horizontal
            return store.command(stableID, axis: other) != nil ? SnapFailure.wrongOrientation.message : "This command no longer exists"
        }
        return engine.perform(cmd, on: w)?.message
    }

    private func detail(for c: Command) -> String {
        var lines = [Self.launcherTitle(c)]
        if let sc = c.shortcut, c.shortcutEnabled { lines.append("Shortcut: \(sc.displayString)") } else { lines.append("Shortcut: none") }
        let inH = store.command(c.stableID, axis: .horizontal) != nil
        let inV = store.command(c.stableID, axis: .vertical) != nil
        lines.append("Displays: " + (inH && inV ? "landscape and portrait" : inH ? "landscape" : "portrait"))
        if c.kind == .custom, let t = c.target.first {
            let (cols, rows) = Grid.size(inH ? .horizontal : .vertical)
            lines.append("Grid: \(t.w)×\(t.h) of \(cols)×\(rows) at column \(t.x + 1), row \(t.y + 1)")
            lines.append("Drag to snap: " + (c.activation.isEmpty || c.activationOff == true ? "off" : "on"))
        }
        lines.append("In menu bar menu: " + (c.inMenuBar ? "yes" : "no"))
        lines.append("In green button menu: " + (c.inGreenButtonMenu ? "yes" : "no"))
        return lines.joined(separator: "\n")
    }

    static func launcherTitle(_ c: Command) -> String {
        guard let key = c.key, c.name == Command.title(for: key) else { return c.name }
        switch key {
        case "left": return "Left Half"
        case "right": return "Right Half"
        case "up": return "Top Half"
        case "down": return "Bottom Half"
        case "topLeft": return "Top Left Quarter"
        case "topRight": return "Top Right Quarter"
        case "bottomLeft": return "Bottom Left Quarter"
        case "bottomRight": return "Bottom Right Quarter"
        case "maximize": return "Maximize Window"
        case "center": return "Center Window"
        case "restore": return "Restore Window"
        case "nextDisplay": return "Move Window to Next Display"
        case "previousDisplay": return "Move Window to Previous Display"
        case "stayOnTop": return "Keep Window on Top"
        default: return c.name
        }
    }

    private static func extraKeywords(_ c: Command) -> [String] {
        var k = [c.name.lowercased()]
        switch c.key {
        case "left", "right", "up", "down": k += ["half", "halves"]
        case "topLeft", "topRight", "bottomLeft", "bottomRight": k += ["quarter", "corner"]
        case "maximize": k += ["fill", "full", "zoom", "fullscreen"]
        case "nextDisplay", "previousDisplay": k += ["monitor", "screen", "display"]
        case "restore": k += ["undo", "original", "previous size"]
        case "center": k += ["middle", "centre"]
        default: if c.name.lowercased().contains("third") { k.append("thirds") }
        }
        return k
    }

    static func symbol(for c: Command) -> String {
        switch c.key {
        case "left": return "rectangle.lefthalf.filled"
        case "right": return "rectangle.righthalf.filled"
        case "up", "topThird", "topTwoThirds": return "rectangle.tophalf.filled"
        case "down", "bottomThird", "bottomTwoThirds": return "rectangle.bottomhalf.filled"
        case "topLeft": return "rectangle.inset.topleft.filled"
        case "topRight": return "rectangle.inset.topright.filled"
        case "bottomLeft": return "rectangle.inset.bottomleft.filled"
        case "bottomRight": return "rectangle.inset.bottomright.filled"
        case "leftThird", "leftTwoThirds": return "rectangle.leadingthird.inset.filled"
        case "rightThird", "rightTwoThirds": return "rectangle.trailingthird.inset.filled"
        case "centerThird", "centerTwoThirds", "center": return "rectangle.center.inset.filled"
        case "maximize": return "rectangle.inset.filled"
        case "restore": return "arrow.uturn.backward.square.fill"
        case "nextDisplay": return "arrow.right.square.fill"
        case "previousDisplay": return "arrow.left.square.fill"
        case "stayOnTop": return "pin.fill"
        default: return "rectangle.dashed"
        }
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

}
