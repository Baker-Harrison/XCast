import CoreGraphics
import Foundation
import XCastKit

struct GridRect: Codable, Hashable {
    var x: Int, y: Int, w: Int, h: Int
    init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
}

enum CommandKind: String, Codable { case custom, special, divider }
enum SpecialType: String, Codable { case nextDisplay, previousDisplay, center, restore, stayOnTop }
enum Axis { case horizontal, vertical }
enum Features { static let stayOnTop = false }
typealias Shortcut = HotKeyCombo

struct CommandDef {
    var kind: CommandKind, name: String, special: SpecialType?, keyCode: Int, modifiers: Int, shortcutOn: Bool
    var target: [GridRect], activation: [GridRect], inGreen: Bool, inMenu: Bool
}

extension HotKeyCombo {
    init(keyCode: Int, modifiers: Int) { self.init(keyCode: UInt32(keyCode), carbonModifiers: UInt32(modifiers)) }
    var pillText: String { displayString }
}

private struct LegacyShortcut: Decodable { var keyCode: Int, modifiers: Int }

struct Command: Codable, Identifiable, Equatable {
    var id = UUID(), key: String?, kind: CommandKind, name: String, special: SpecialType?, shortcut: Shortcut?
    var shortcutEnabled: Bool, target: [GridRect], activation: [GridRect]
    var inGreenButtonMenu: Bool, inMenuBar: Bool, activationOff: Bool?

    var stableID: String { key ?? id.uuidString }
    var displayName: String { kind == .divider ? "Divider" : name }
    var isHiddenFeature: Bool { special == .stayOnTop && !Features.stayOnTop }

    enum CodingKeys: String, CodingKey {
        case id, key, kind, name, special, shortcut, shortcutEnabled, target, activation, inGreenButtonMenu, inMenuBar, activationOff
    }

    init(def d: CommandDef) {
        kind = d.kind; key = d.kind == .divider ? nil : d.name; special = d.special
        shortcut = d.keyCode >= 0 ? Shortcut(keyCode: d.keyCode, modifiers: d.modifiers) : nil
        shortcutEnabled = d.shortcutOn && d.keyCode >= 0
        target = d.target; activation = d.activation; inGreenButtonMenu = d.inGreen; inMenuBar = d.inMenu
        activationOff = nil; name = Command.title(for: d.name)
    }

    init(custom name: String) {
        kind = .custom; self.name = name; key = nil; special = nil; shortcut = nil; shortcutEnabled = false
        target = []; activation = []; inGreenButtonMenu = true; inMenuBar = true; activationOff = nil
    }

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
        key = try c.decodeIfPresent(String.self, forKey: .key)
            ?? (kind == .special ? special?.rawValue : kind == .custom ? Command.defaultKey(forTitle: name) : nil)
    }

    static func divider() -> Command { var c = Command(custom: ""); c.kind = .divider; return c }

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
    static func defaultKey(forTitle title: String) -> String? { titles.first { $0.value == title }?.key }
}

enum Grid {
    static func size(_ axis: Axis) -> (cols: Int, rows: Int) { axis == .horizontal ? (24, 12) : (12, 24) }
    static func axis(of frame: CGRect) -> Axis { frame.height > frame.width ? .vertical : .horizontal }

    static func layout(_ segments: [GridRect], in vis: CGRect, axis: Axis, padding: CGFloat?, fitTightly: Bool) -> CGRect {
        let (cols, rows) = size(axis)
        let cw = vis.width / CGFloat(cols), rh = vis.height / CGFloat(rows)
        let union = segments.reduce(CGRect.null) { acc, s in
            acc.union(CGRect(x: vis.minX + CGFloat(s.x) * cw, y: vis.maxY - CGFloat(s.y + s.h) * rh,
                             width: CGFloat(s.w) * cw, height: CGFloat(s.h) * rh))
        }
        guard !union.isNull else { return vis }
        guard let p = padding else { return union.integral }
        let edge: (Bool) -> CGFloat = { $0 ? (fitTightly ? 0 : p) : p / 2 }
        let l = edge(abs(union.minX - vis.minX) < 1), r = edge(abs(union.maxX - vis.maxX) < 1)
        let b = edge(abs(union.minY - vis.minY) < 1), t = edge(abs(union.maxY - vis.maxY) < 1)
        return CGRect(x: union.minX + l, y: union.minY + b, width: union.width - l - r, height: union.height - b - t).integral
    }
}

enum GridEditor {
    static func key(_ c: Int, _ r: Int) -> Int { r * 100 + c }
    static func cells(_ segs: [GridRect]) -> Set<Int> {
        var s = Set<Int>()
        for g in segs { for r in g.y..<(g.y + g.h) { for c in g.x..<(g.x + g.w) { s.insert(key(c, r)) } } }
        return s
    }
    static func segments(from on: Set<Int>, cols: Int, rows: Int) -> [GridRect] {
        var out: [GridRect] = []
        for r in 0..<rows {
            var c = 0
            while c < cols {
                if on.contains(key(c, r)) {
                    var e = c; while e < cols && on.contains(key(e, r)) { e += 1 }
                    let run = GridRect(c, r, e - c, 1)
                    if let i = out.lastIndex(where: { $0.x == run.x && $0.w == run.w && $0.y + $0.h == run.y }) { out[i].h += 1 } else { out.append(run) }
                    c = e
                } else { c += 1 }
            }
        }
        return out
    }
}
