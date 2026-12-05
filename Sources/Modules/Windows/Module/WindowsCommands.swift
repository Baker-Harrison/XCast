import AppKit
import XCastCore
import XCastKit

extension WindowsModule {
    private static let keywords = ["window", "snap", "magnet", "resize", "move", "tile", "layout", "arrange"]
    private static let extraLayouts: [WindowPosition] = [.almostMaximize, .maximizeHeight, .reasonableSize]
    private static let launcherTitles: [String: String] = [
        "left": "Left Half", "right": "Right Half", "up": "Top Half", "down": "Bottom Half",
        "topLeft": "Top Left Quarter", "topRight": "Top Right Quarter", "bottomLeft": "Bottom Left Quarter", "bottomRight": "Bottom Right Quarter",
        "maximize": "Maximize Window", "center": "Center Window", "restore": "Restore Window",
        "nextDisplay": "Move Window to Next Display", "previousDisplay": "Move Window to Previous Display", "stayOnTop": "Keep Window on Top",
    ]
    private static let symbols: [String: String] = [
        "left": "rectangle.lefthalf.filled", "right": "rectangle.righthalf.filled",
        "up": "rectangle.tophalf.filled", "topThird": "rectangle.tophalf.filled", "topTwoThirds": "rectangle.tophalf.filled",
        "down": "rectangle.bottomhalf.filled", "bottomThird": "rectangle.bottomhalf.filled", "bottomTwoThirds": "rectangle.bottomhalf.filled",
        "topLeft": "rectangle.inset.topleft.filled", "topRight": "rectangle.inset.topright.filled",
        "bottomLeft": "rectangle.inset.bottomleft.filled", "bottomRight": "rectangle.inset.bottomright.filled",
        "leftThird": "rectangle.leadingthird.inset.filled", "leftTwoThirds": "rectangle.leadingthird.inset.filled",
        "rightThird": "rectangle.trailingthird.inset.filled", "rightTwoThirds": "rectangle.trailingthird.inset.filled",
        "centerThird": "rectangle.center.inset.filled", "centerTwoThirds": "rectangle.center.inset.filled", "center": "rectangle.center.inset.filled",
        "maximize": "rectangle.inset.filled", "restore": "arrow.uturn.backward.square.fill",
        "nextDisplay": "arrow.right.square.fill", "previousDisplay": "arrow.left.square.fill", "stayOnTop": "pin.fill",
    ]

    public func commands() -> [ModuleCommand] {
        var list = store.value.launcherCommands.map(snapCommand) + Self.extraLayouts.map(layoutCommand)
        list.append(ModuleCommand(id: "commands", title: "Window Snapping Commands", subtitle: "Every layout, with its shortcut",
                                  icon: .symbol(symbol, color), keywords: Self.keywords + ["list", "shortcuts", "grid"],
                                  action: .list(title: "Window Snapping", placeholder: "Search commands…") { [weak self] in
            guard let self else { return [] }
            return self.store.value.launcherCommands.map { self.snapCommand($0).detail(self.detail(for: $0)) }
        }))
        let dragOn = store.snapWindows, greenOn = store.showGreenButtonMenu
        list.append(command("toggle-drag", "Turn \(dragOn ? "Off" : "On") Drag to Snap",
                            symbol: dragOn ? "hand.raised.slash.fill" : "hand.draw.fill", keywords: Self.keywords + ["drag", "mouse", "edge"]) { [store] in
            store.snapWindows.toggle(); return "Drag to snap is \(store.snapWindows ? "on" : "off")"
        })
        list.append(command("toggle-green", "Turn \(greenOn ? "Off" : "On") Green Button Menu",
                            symbol: "circle.fill", keywords: Self.keywords + ["green", "zoom", "traffic", "popover", "hover"]) { [store] in
            store.showGreenButtonMenu.toggle(); return "Green button menu is \(store.showGreenButtonMenu ? "on" : "off")"
        })
        if let app = context.host.previousApp(), let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier {
            let appName = app.localizedName ?? bundleID, ignored = store.ignoredApps.contains(bundleID)
            list.append(ModuleCommand(id: "ignore-app",
                                      title: ignored ? "Stop Ignoring \(appName) in Window Snapping" : "Ignore \(appName) in Window Snapping",
                                      subtitle: ignored ? "Its windows can be snapped again" : "Its windows won’t snap or respond to shortcuts",
                                      icon: .fileIcon(app.bundleURL?.path, fallback: ignored ? "eye.fill" : "eye.slash.fill", color),
                                      keywords: Self.keywords + ["ignore", "exclude", "app"],
                                      action: .run { [store] in store.toggleIgnored(bundleID); return store.isIgnored(bundleID) ? "Ignoring \(appName)" : "No longer ignoring \(appName)" }))
        }
        list.append(command("settings", "Window Snapping Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "shortcuts", "commands"]) { [weak self] in self?.showSettings(); return nil })
        return list
    }

    private func snapCommand(_ c: Command) -> ModuleCommand {
        let stableID = c.stableID
        var extras: [ModuleAction] = []
        if let sc = c.shortcut {
            let on = c.shortcutEnabled
            extras.append(ModuleAction(on ? "Turn Off Shortcut \(sc.displayString)" : "Turn On Shortcut \(sc.displayString)", symbol: "keyboard") { [store] in
                store.update(stableID) { $0.shortcutEnabled = !on }; return on ? "Shortcut off" : "Shortcut on"
            })
        }
        let inMenu = c.inMenuBar
        extras.append(ModuleAction(inMenu ? "Hide from Menu Bar Menu" : "Show in Menu Bar Menu", symbol: "menubar.rectangle") { [store] in
            store.update(stableID) { $0.inMenuBar = !inMenu }; return nil
        })
        extras.append(ModuleAction("Edit Commands and Shortcuts", symbol: "slider.horizontal.3") { [weak self] in self?.showSettings(); return nil })
        return ModuleCommand(id: "cmd-\(stableID)", title: Self.launcherTitle(c), subtitle: "Window Snapping",
                             icon: .symbol(Self.symbol(for: c), color), keywords: Self.keywords + Self.extraKeywords(c),
                             action: .run { [weak self] in self?.run(stableID) })
            .accessory(c.shortcutEnabled ? c.shortcut?.displayString : nil).extraActions(extras)
    }

    private func layoutCommand(_ position: WindowPosition) -> ModuleCommand {
        ModuleCommand(id: "layout-\(position.rawValue)", title: position.title, subtitle: "Window Snapping",
                      icon: .symbol(position.symbolName, color), keywords: Self.keywords + ["resize", "move", position.title.lowercased()],
                      action: .run { [weak self] in self?.runLayout(position) })
    }

    func showSettings() { context.host.openSettings(id) }

    private func withTargetWindow(_ body: (ManagedWindow) -> String?) -> String? {
        guard context.isGranted(.accessibility) else { context.host.openPermissions(); return SnapFailure.noPermission.message }
        guard let app = context.host.previousApp(), app.bundleIdentifier != Bundle.main.bundleIdentifier,
              let w = engine.focusedWindow(of: app) else { return SnapFailure.noWindow.message }
        return body(w)
    }

    func runLayout(_ position: WindowPosition) -> String? { withTargetWindow { engine.place(position, on: $0)?.message } }

    func run(_ stableID: String) -> String? {
        withTargetWindow { w in
            guard let f = w.frame else { return SnapFailure.noWindow.message }
            let axis = WindowEngine.axis(of: engine.screen(containing: f))
            guard let cmd = store.command(stableID, axis: axis) else {
                let other: Axis = axis == .horizontal ? .vertical : .horizontal
                return store.command(stableID, axis: other) != nil ? SnapFailure.wrongOrientation.message : "This command no longer exists"
            }
            return engine.perform(cmd, on: w)?.message
        }
    }

    private func detail(for c: Command) -> String {
        let inH = store.command(c.stableID, axis: .horizontal) != nil, inV = store.command(c.stableID, axis: .vertical) != nil
        var lines = [Self.launcherTitle(c), "Shortcut: " + (c.shortcutEnabled ? c.shortcut?.displayString ?? "none" : "none"),
                     "Displays: " + (inH && inV ? "landscape and portrait" : inH ? "landscape" : "portrait")]
        if c.kind == .custom, let t = c.target.first {
            let (cols, rows) = Grid.size(inH ? .horizontal : .vertical)
            lines += ["Grid: \(t.w)×\(t.h) of \(cols)×\(rows) at column \(t.x + 1), row \(t.y + 1)",
                      "Drag to snap: " + (c.activation.isEmpty || c.activationOff == true ? "off" : "on")]
        }
        return (lines + ["In menu bar menu: " + (c.inMenuBar ? "yes" : "no"), "In green button menu: " + (c.inGreenButtonMenu ? "yes" : "no")]).joined(separator: "\n")
    }

    static func launcherTitle(_ c: Command) -> String {
        guard let key = c.key, c.name == Command.title(for: key) else { return c.name }
        return launcherTitles[key] ?? c.name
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

    static func symbol(for c: Command) -> String { c.key.flatMap { symbols[$0] } ?? "rectangle.dashed" }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }
}
