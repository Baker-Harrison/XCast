import AppKit
import Carbon.HIToolbox
import Combine
import XCastKit

/// A rectangle on the virtual grid: 24x12 on landscape displays, 12x24 on portrait ones.
struct GridRect: Codable, Hashable {
    var x: Int, y: Int, w: Int, h: Int
    init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
}

enum CommandKind: String, Codable { case custom, special, divider }
enum SpecialType: String, Codable { case nextDisplay, previousDisplay, center, restore, stayOnTop }

/// Static definition used to seed the command list.
struct CommandDef {
    var kind: CommandKind
    var name: String
    var special: SpecialType?
    var keyCode: Int
    var modifiers: Int
    var shortcutOn: Bool
    var target: [GridRect]
    var activation: [GridRect]
    var inGreen: Bool
    var inMenu: Bool
}

/// Shortcuts are XCast hotkey combos (Carbon key code + Carbon modifier mask).
typealias Shortcut = HotKeyCombo

extension HotKeyCombo {
    init(keyCode: Int, modifiers: Int) {
        self.init(keyCode: UInt32(keyCode), carbonModifiers: UInt32(modifiers))
    }

    /// Shown in menus and the shortcut field, in XCast's notation (⌃⌥←).
    var pillText: String { displayString }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if carbonModifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if carbonModifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if carbonModifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        return f
    }
}

/// How the standalone app stored a shortcut: {"keyCode": 123, "modifiers": 6144}.
private struct LegacyShortcut: Decodable {
    var keyCode: Int
    var modifiers: Int
}

struct Command: Codable, Identifiable, Equatable {
    var id = UUID()
    /// The default command this came from ("left", "nextDisplay"…); nil for commands the user made.
    var key: String?
    var kind: CommandKind
    var name: String
    var special: SpecialType?
    var shortcut: Shortcut?
    var shortcutEnabled: Bool
    var target: [GridRect]
    var activation: [GridRect]
    var inGreenButtonMenu: Bool
    var inMenuBar: Bool
    var activationOff: Bool?

    /// Same for a command's landscape and portrait versions, and across launches.
    var stableID: String { key ?? id.uuidString }

    var displayName: String {
        if kind == .divider { return "Divider" }
        return name
    }

    enum CodingKeys: String, CodingKey {
        case id, key, kind, name, special, shortcut, shortcutEnabled, target, activation, inGreenButtonMenu, inMenuBar, activationOff
    }

    init(def d: CommandDef) {
        kind = d.kind
        key = d.kind == .divider ? nil : d.name
        special = d.special
        shortcut = d.keyCode >= 0 ? Shortcut(keyCode: d.keyCode, modifiers: d.modifiers) : nil
        shortcutEnabled = d.shortcutOn && d.keyCode >= 0
        target = d.target
        activation = d.activation
        inGreenButtonMenu = d.inGreen
        inMenuBar = d.inMenu
        activationOff = nil
        name = Command.title(for: d.name)
    }

    init(custom name: String) {
        kind = .custom; self.name = name; key = nil; special = nil; shortcut = nil; shortcutEnabled = false
        target = []; activation = []; inGreenButtonMenu = true; inMenuBar = true; activationOff = nil
    }

    /// Reads both this module's format and the standalone app's (no key, shortcut as keyCode/modifiers).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(CommandKind.self, forKey: .kind)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        special = try c.decodeIfPresent(SpecialType.self, forKey: .special)
        if let combo = try? c.decodeIfPresent(HotKeyCombo.self, forKey: .shortcut) {
            shortcut = combo
        } else if let old = try? c.decodeIfPresent(LegacyShortcut.self, forKey: .shortcut) {
            shortcut = Shortcut(keyCode: old.keyCode, modifiers: old.modifiers)
        } else {
            shortcut = nil
        }
        shortcutEnabled = try c.decodeIfPresent(Bool.self, forKey: .shortcutEnabled) ?? false
        target = try c.decodeIfPresent([GridRect].self, forKey: .target) ?? []
        activation = try c.decodeIfPresent([GridRect].self, forKey: .activation) ?? []
        inGreenButtonMenu = try c.decodeIfPresent(Bool.self, forKey: .inGreenButtonMenu) ?? true
        inMenuBar = try c.decodeIfPresent(Bool.self, forKey: .inMenuBar) ?? true
        activationOff = try c.decodeIfPresent(Bool.self, forKey: .activationOff)
        if let k = try c.decodeIfPresent(String.self, forKey: .key) {
            key = k
        } else if kind == .special, let s = special {
            key = s.rawValue
        } else if kind == .custom {
            key = Command.defaultKey(forTitle: name)
        } else {
            key = nil
        }
    }

    static func divider() -> Command {
        var c = Command(custom: ""); c.kind = .divider; return c
    }

    static let titles: [String: String] = [
        "left": "Left", "right": "Right", "up": "Top", "down": "Bottom",
        "topLeft": "Top Left", "topRight": "Top Right", "bottomLeft": "Bottom Left", "bottomRight": "Bottom Right",
        "leftThird": "Left Third", "centerThird": "Center Third", "rightThird": "Right Third",
        "topThird": "Top Third", "bottomThird": "Bottom Third",
        "leftTwoThirds": "Left Two Thirds", "centerTwoThirds": "Center Two Thirds", "rightTwoThirds": "Right Two Thirds",
        "topTwoThirds": "Top Two Thirds", "bottomTwoThirds": "Bottom Two Thirds",
        "nextDisplay": "Next Display", "previousDisplay": "Previous Display",
        "maximize": "Maximize", "center": "Center", "restore": "Restore", "stayOnTop": "Stay On Top",
    ]

    static func title(for key: String) -> String { titles[key] ?? key }

    static func defaultKey(forTitle title: String) -> String? {
        titles.first { $0.value == title }?.key
    }
}

enum Axis { case horizontal, vertical }

/// Feature flags from the original (Stay On Top ships disabled and is hidden everywhere).
enum Features { static let stayOnTop = false }

extension Command {
    var isHiddenFeature: Bool { special == .stayOnTop && !Features.stayOnTop }
}

/// Grid geometry, independent of any screen so it can be tested.
enum Grid {
    static func size(_ axis: Axis) -> (cols: Int, rows: Int) { axis == .horizontal ? (24, 12) : (12, 24) }
    static func axis(of frame: CGRect) -> Axis { frame.height > frame.width ? .vertical : .horizontal }

    /// The rectangle (AppKit coordinates) covered by grid segments on a visible frame, with optional margins:
    /// half the margin on edges shared with other windows, the full margin on screen edges (none when fitting tightly).
    static func layout(_ segments: [GridRect], in vis: CGRect, axis: Axis, padding: CGFloat?, fitTightly: Bool) -> CGRect {
        let (cols, rows) = size(axis)
        let cw = vis.width / CGFloat(cols), rh = vis.height / CGFloat(rows)
        var union = CGRect.null
        for s in segments {
            let r = CGRect(x: vis.minX + CGFloat(s.x) * cw,
                           y: vis.maxY - CGFloat(s.y + s.h) * rh,
                           width: CGFloat(s.w) * cw, height: CGFloat(s.h) * rh)
            union = union.union(r)
        }
        guard !union.isNull else { return vis }
        guard let p = padding else { return union.integral }
        var out = union
        let edge: (Bool) -> CGFloat = { atEdge in atEdge ? (fitTightly ? 0 : p) : p / 2 }
        let l = edge(abs(union.minX - vis.minX) < 1), r = edge(abs(union.maxX - vis.maxX) < 1)
        let b = edge(abs(union.minY - vis.minY) < 1), t = edge(abs(union.maxY - vis.maxY) < 1)
        out.origin.x += l; out.size.width -= l + r
        out.origin.y += b; out.size.height -= b + t
        return out.integral
    }
}

/// Turns painted grid cells into rectangles and back (activation-area editor).
enum GridEditor {
    static func key(_ c: Int, _ r: Int) -> Int { r * 100 + c }
    static func cells(_ segs: [GridRect]) -> Set<Int> {
        var s = Set<Int>()
        for g in segs { for r in g.y..<(g.y + g.h) { for c in g.x..<(g.x + g.w) { s.insert(key(c, r)) } } }
        return s
    }
    /// Merge cells into rectangles: horizontal runs per row, then identical stacked runs.
    static func segments(from on: Set<Int>, cols: Int, rows: Int) -> [GridRect] {
        var runs: [GridRect] = []
        for r in 0..<rows {
            var c = 0
            while c < cols {
                if on.contains(key(c, r)) {
                    var e = c; while e < cols && on.contains(key(e, r)) { e += 1 }
                    runs.append(GridRect(c, r, e - c, 1)); c = e
                } else { c += 1 }
            }
        }
        var out: [GridRect] = []
        for run in runs {
            if let i = out.lastIndex(where: { $0.x == run.x && $0.w == run.w && $0.y + $0.h == run.y }) { out[i].h += 1 } else { out.append(run) }
        }
        return out
    }
}

// MARK: - Preferences

enum GreenButtonAppearance: String, CaseIterable { case standard = "Standard", compact = "Compact", horizontal = "Horizontal" }
enum GreenButtonModifier: String, CaseIterable { case control = "Control", command = "Command" }
enum AreaAppearance: String, CaseIterable { case automatic = "Automatic", custom = "Custom" }
enum TargetAppearance: String, CaseIterable { case automatic = "Automatic", light = "Light", dark = "Dark", inverse = "Inverse", custom = "Custom" }

/// Commands and preferences, in UserDefaults under "windows.".
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    nonisolated static let prefix = "windows."
    /// Where the standalone app kept its settings.
    nonisolated static let legacyDomain = "dev.local.magnetclone"
    nonisolated static let migratedKey = "windows.migratedLegacyDefaults"
    /// Keys carried over from the standalone app (login item and menu bar icon settings belong to XCast now).
    nonisolated static let legacyKeys = [
        "horizontalCommands", "verticalCommands", "snapWindows", "restoreToOriginalSize",
        "showGreenButtonMenu", "greenButtonDelay", "greenButtonAppearance", "greenButtonModifier",
        "paddingEnabled", "padding", "fitTightlyToScreenEdges", "highlightActivationAreas",
        "activationAreaAppearance", "activationAreaScale", "activationAreaEdgeWidth", "activationAreaOutline",
        "targetAreaAppearance", "targetAreaOutline", "ignoredApps", "preferencesSync",
    ]

    /// Copies the standalone app's settings once, without overwriting anything already set here.
    nonisolated static func migrateLegacyDefaults(from old: UserDefaults?, to d: UserDefaults) {
        guard !d.bool(forKey: migratedKey) else { return }
        d.set(true, forKey: migratedKey)
        guard let old else { return }
        for k in legacyKeys where d.object(forKey: prefix + k) == nil {
            if let v = old.object(forKey: k) { d.set(v, forKey: prefix + k) }
        }
    }

    private let d = UserDefaults.standard
    private func put(_ v: Any, _ k: String) { d.set(v, forKey: Store.prefix + k) }

    @Published var horizontalCommands: [Command] { didSet { save(horizontalCommands, "horizontalCommands") } }
    @Published var verticalCommands: [Command] { didSet { save(verticalCommands, "verticalCommands") } }

    @Published var snapWindows: Bool { didSet { put(snapWindows, "snapWindows") } }
    @Published var restoreToOriginalSize: Bool { didSet { put(restoreToOriginalSize, "restoreToOriginalSize") } }

    @Published var showGreenButtonMenu: Bool { didSet { put(showGreenButtonMenu, "showGreenButtonMenu") } }
    @Published var greenButtonDelay: Double { didSet { put(greenButtonDelay, "greenButtonDelay") } }
    @Published var greenButtonAppearance: GreenButtonAppearance { didSet { put(greenButtonAppearance.rawValue, "greenButtonAppearance") } }
    @Published var greenButtonModifier: GreenButtonModifier { didSet { put(greenButtonModifier.rawValue, "greenButtonModifier") } }

    @Published var paddingEnabled: Bool { didSet { put(paddingEnabled, "paddingEnabled") } }
    @Published var padding: Double { didSet { put(padding, "padding") } }
    @Published var fitTightlyToScreenEdges: Bool { didSet { put(fitTightlyToScreenEdges, "fitTightlyToScreenEdges") } }

    @Published var highlightActivationAreas: Bool { didSet { put(highlightActivationAreas, "highlightActivationAreas") } }
    @Published var activationAreaAppearance: AreaAppearance { didSet { put(activationAreaAppearance.rawValue, "activationAreaAppearance") } }
    @Published var activationAreaScale: Double { didSet { put(activationAreaScale, "activationAreaScale") } }
    @Published var activationAreaEdgeWidth: Double { didSet { put(activationAreaEdgeWidth, "activationAreaEdgeWidth") } }
    @Published var activationAreaOutline: Double { didSet { put(activationAreaOutline, "activationAreaOutline") } }
    @Published var targetAreaAppearance: TargetAppearance { didSet { put(targetAreaAppearance.rawValue, "targetAreaAppearance") } }
    @Published var targetAreaOutline: Double { didSet { put(targetAreaOutline, "targetAreaOutline") } }

    @Published var ignoredApps: [String] { didSet { put(ignoredApps, "ignoredApps") } }

    /// True while the shortcut field is listening, so global shortcuts don't fire instead.
    @Published var recordingShortcut = false

    private init() {
        let d = UserDefaults.standard
        Store.migrateLegacyDefaults(from: UserDefaults(suiteName: Store.legacyDomain), to: d)
        let p = Store.prefix
        func load(_ key: String, _ defs: [CommandDef]) -> [Command] {
            if let data = d.data(forKey: p + key),
               let cmds = try? JSONDecoder().decode([Command].self, from: data) { return cmds }
            return defs.map(Command.init(def:))
        }
        horizontalCommands = load("horizontalCommands", DefaultCommands.horizontal)
        verticalCommands = load("verticalCommands", DefaultCommands.vertical)

        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: p + k) as? Bool ?? def }
        func n(_ k: String, _ def: Double) -> Double { (d.object(forKey: p + k) as? NSNumber)?.doubleValue ?? def }
        func s(_ k: String) -> String { d.string(forKey: p + k) ?? "" }
        snapWindows = b("snapWindows", true)
        restoreToOriginalSize = b("restoreToOriginalSize", true)
        showGreenButtonMenu = b("showGreenButtonMenu", true)
        greenButtonDelay = n("greenButtonDelay", 0.5)
        greenButtonAppearance = GreenButtonAppearance(rawValue: s("greenButtonAppearance")) ?? .standard
        greenButtonModifier = GreenButtonModifier(rawValue: s("greenButtonModifier")) ?? .control
        paddingEnabled = b("paddingEnabled", false)
        padding = n("padding", 8)
        fitTightlyToScreenEdges = b("fitTightlyToScreenEdges", false)
        highlightActivationAreas = b("highlightActivationAreas", false)
        activationAreaAppearance = AreaAppearance(rawValue: s("activationAreaAppearance")) ?? .automatic
        activationAreaScale = n("activationAreaScale", 0.8)
        activationAreaEdgeWidth = n("activationAreaEdgeWidth", 8)
        activationAreaOutline = n("activationAreaOutline", 1)
        targetAreaAppearance = TargetAppearance(rawValue: s("targetAreaAppearance")) ?? .automatic
        targetAreaOutline = n("targetAreaOutline", 2)
        ignoredApps = d.stringArray(forKey: p + "ignoredApps") ?? []
    }

    private func save(_ cmds: [Command], _ key: String) {
        if let data = try? JSONEncoder().encode(cmds) { put(data, key) }
    }

    /// Re-reads everything from UserDefaults (used after an iCloud pull).
    func reloadFromDefaults() {
        let fresh = Store()
        horizontalCommands = fresh.horizontalCommands; verticalCommands = fresh.verticalCommands
        snapWindows = fresh.snapWindows; restoreToOriginalSize = fresh.restoreToOriginalSize
        showGreenButtonMenu = fresh.showGreenButtonMenu; greenButtonDelay = fresh.greenButtonDelay
        greenButtonAppearance = fresh.greenButtonAppearance; greenButtonModifier = fresh.greenButtonModifier
        paddingEnabled = fresh.paddingEnabled; padding = fresh.padding; fitTightlyToScreenEdges = fresh.fitTightlyToScreenEdges
        highlightActivationAreas = fresh.highlightActivationAreas; activationAreaAppearance = fresh.activationAreaAppearance
        activationAreaScale = fresh.activationAreaScale; activationAreaEdgeWidth = fresh.activationAreaEdgeWidth
        activationAreaOutline = fresh.activationAreaOutline; targetAreaAppearance = fresh.targetAreaAppearance
        targetAreaOutline = fresh.targetAreaOutline; ignoredApps = fresh.ignoredApps
    }

    func commands(_ axis: Axis) -> [Command] { axis == .horizontal ? horizontalCommands : verticalCommands }

    /// The command with this stable id in one orientation's list.
    func command(_ stableID: String, axis: Axis) -> Command? {
        commands(axis).first { $0.kind != .divider && $0.stableID == stableID }
    }

    /// Changes a command in both orientations' lists (they share stable ids).
    func update(_ stableID: String, _ change: (inout Command) -> Void) {
        for i in horizontalCommands.indices where horizontalCommands[i].kind != .divider && horizontalCommands[i].stableID == stableID {
            change(&horizontalCommands[i])
        }
        for i in verticalCommands.indices where verticalCommands[i].kind != .divider && verticalCommands[i].stableID == stableID {
            change(&verticalCommands[i])
        }
    }

    func isIgnored(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return ignoredApps.contains(bundleID)
    }

    func toggleIgnored(_ bundleID: String) {
        if let i = ignoredApps.firstIndex(of: bundleID) { ignoredApps.remove(at: i) } else { ignoredApps.append(bundleID) }
    }

    func resetCommands() {
        horizontalCommands = DefaultCommands.horizontal.map(Command.init(def:))
        verticalCommands = DefaultCommands.vertical.map(Command.init(def:))
    }
    func resetPreferences() {
        snapWindows = true; restoreToOriginalSize = true
        showGreenButtonMenu = true; greenButtonDelay = 0.5; greenButtonAppearance = .standard; greenButtonModifier = .control
        paddingEnabled = false; padding = 8; fitTightlyToScreenEdges = false
        highlightActivationAreas = false; activationAreaAppearance = .automatic
        activationAreaScale = 0.8; activationAreaEdgeWidth = 8; activationAreaOutline = 1
        targetAreaAppearance = .automatic; targetAreaOutline = 2
    }
}
