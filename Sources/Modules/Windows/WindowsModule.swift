import AppKit
import ApplicationServices
import XCastCore
import Combine
import SwiftUI
import XCastKit

@MainActor
public final class WindowsModule: XCastModule {
    public let id = "windows"
    public let name = "Window Snapping"
    public let summary = "Snap windows by dragging them to screen edges, with a shortcut for every layout and a menu on the green button."
    public let symbol = "rectangle.split.2x2.fill"
    public let color = Color.cyan

    private var menu: MenuController?
    private var cancellables = Set<AnyCancellable>()

    private var store: Store { .shared }
    private var engine: WindowEngine { .shared }

    public init() {}

    public func start() {
        guard menu == nil else { return }
        menu = MenuController()
        HotKeyCenter.shared.reload()
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)
        store.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { _ in HotKeyCenter.shared.reload() }
            .store(in: &cancellables)
        DragSnapper.shared.start()
        GreenButtonMenu.shared.start()
        CloudSync.shared.start()
    }

    public func stop() {
        guard menu != nil else { return }
        cancellables.removeAll()
        HotKeyCenter.shared.stop()
        DragSnapper.shared.stop()
        GreenButtonMenu.shared.stop()
        CloudSync.shared.stop()
        engine.stopFloating()
        menu = nil
    }

    private static let keywords = ["window", "snap", "magnet", "resize", "move", "tile", "layout", "arrange"]

    private func launcherEntries() -> [Command] {
        var seen = Set<String>()
        var out: [Command] = []
        for c in store.horizontalCommands + store.verticalCommands where c.kind != .divider && !c.isHiddenFeature {
            guard seen.insert(c.stableID).inserted else { continue }
            out.append(c)
        }
        return out
    }

    private static let extraLayouts: [WindowPosition] = [.almostMaximize, .maximizeHeight, .reasonableSize]

    public func commands() -> [ModuleCommand] {
        var list = launcherEntries().map(snapCommand)
        list += Self.extraLayouts.map(layoutCommand)

        list.append(ModuleCommand(id: "commands", title: "Window Snapping Commands", subtitle: "Every layout, with its shortcut",
                                  symbol: symbol, color: color, keywords: Self.keywords + ["list", "shortcuts", "grid"],
                                  action: .list(title: "Window Snapping", placeholder: "Search commands…") { [weak self] in
            guard let self else { return [] }
            return self.launcherEntries().map { cmd in
                var c = self.snapCommand(cmd)
                c.detail = self.detail(for: cmd)
                return c
            }
        }))

        let dragOn = store.snapWindows
        list.append(command("toggle-drag", dragOn ? "Turn Off Drag to Snap" : "Turn On Drag to Snap",
                            symbol: dragOn ? "hand.raised.slash.fill" : "hand.draw.fill",
                            keywords: Self.keywords + ["drag", "mouse", "edge"]) {
            Store.shared.snapWindows.toggle()
            return Store.shared.snapWindows ? "Drag to snap is on" : "Drag to snap is off"
        })
        let greenOn = store.showGreenButtonMenu
        list.append(command("toggle-green", greenOn ? "Turn Off Green Button Menu" : "Turn On Green Button Menu",
                            symbol: "circle.fill", keywords: Self.keywords + ["green", "zoom", "traffic", "popover", "hover"]) {
            Store.shared.showGreenButtonMenu.toggle()
            return Store.shared.showGreenButtonMenu ? "Green button menu is on" : "Green button menu is off"
        })
        if let app = XCastHost.previousApp(), let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier {
            let appName = app.localizedName ?? bundleID
            let ignored = store.ignoredApps.contains(bundleID)
            list.append(ModuleCommand(id: "ignore-app",
                                      title: ignored ? "Stop Ignoring \(appName) in Window Snapping" : "Ignore \(appName) in Window Snapping",
                                      subtitle: ignored ? "Its windows can be snapped again" : "Its windows won’t snap or respond to shortcuts",
                                      symbol: ignored ? "eye.fill" : "eye.slash.fill", color: color, iconPath: app.bundleURL?.path,
                                      keywords: Self.keywords + ["ignore", "exclude", "app"],
                                      action: .run {
                Store.shared.toggleIgnored(bundleID)
                return Store.shared.ignoredApps.contains(bundleID) ? "Ignoring \(appName)" : "No longer ignoring \(appName)"
            }))
        }
        list.append(command("settings", "Window Snapping Settings", symbol: "gearshape.fill",
                            keywords: Self.keywords + ["preferences", "options", "shortcuts", "commands"]) { [weak self] in
            self?.openSettings()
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
                                       symbol: "keyboard") {
                Store.shared.update(stableID) { $0.shortcutEnabled = !on }
                return on ? "Shortcut off" : "Shortcut on"
            })
        }
        let inMenu = c.inMenuBar
        extras.append(ModuleAction(inMenu ? "Hide from Menu Bar Menu" : "Show in Menu Bar Menu", symbol: "menubar.rectangle") {
            Store.shared.update(stableID) { $0.inMenuBar = !inMenu }
            return nil
        })
        extras.append(ModuleAction("Edit Commands and Shortcuts", symbol: "slider.horizontal.3") { [weak self] in
            self?.openSettings()
            return nil
        })
        return ModuleCommand(id: "cmd-\(stableID)", title: Self.launcherTitle(c), subtitle: "Window Snapping",
                             symbol: Self.symbol(for: c), color: color,
                             keywords: Self.keywords + Self.extraKeywords(c),
                             accessory: c.shortcutEnabled ? c.shortcut?.displayString : nil,
                             action: .run { [weak self] in self?.run(stableID) },
                             extraActions: extras)
    }

    private func layoutCommand(_ position: WindowPosition) -> ModuleCommand {
        ModuleCommand(id: "layout-\(position.rawValue)", title: position.title, subtitle: "Window Snapping",
                      symbol: position.symbolName, color: color,
                      keywords: Self.keywords + ["resize", "move", position.title.lowercased()],
                      action: .run { [weak self] in self?.runLayout(position) })
    }

    func runLayout(_ position: WindowPosition) -> String? {
        guard Permission.accessibility.isGranted else {
            XCastHost.openPermissions()
            return SnapFailure.noPermission.message
        }
        guard let app = XCastHost.previousApp(), app.bundleIdentifier != Bundle.main.bundleIdentifier,
            let w = engine.focusedWindow(of: app) else { return SnapFailure.noWindow.message }
        return engine.place(position, on: w)?.message
    }

    func run(_ stableID: String) -> String? {
        guard Permission.accessibility.isGranted else {
            XCastHost.openPermissions()
            return SnapFailure.noPermission.message
        }
        guard let app = XCastHost.previousApp(), app.bundleIdentifier != Bundle.main.bundleIdentifier,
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
        ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                      keywords: keywords, action: .run(run))
    }

    public func menuItems() -> [NSMenuItem] {
        guard let menu else { return [] }
        return [menu.makeMenuItem()]
    }

    public func settingsView() -> AnyView? {
        AnyView(WindowsSettingsView())
    }

    public var permissions: [ModulePermission] {
        [ModulePermission(.accessibility, reason: "Move and resize windows, snap the ones you drag to screen edges, and show the green button menu.")]
    }
}
