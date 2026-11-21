import CoreGraphics
import Foundation
import XCastKit

struct GridRect: Codable, Hashable {
    var x: Int, y: Int, w: Int, h: Int
    init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
}

enum CommandKind: String, Codable { case custom, special, divider }
enum SpecialType: String, Codable { case nextDisplay, previousDisplay, center, restore, stayOnTop }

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

typealias Shortcut = HotKeyCombo

extension HotKeyCombo {
    init(keyCode: Int, modifiers: Int) {
        self.init(keyCode: UInt32(keyCode), carbonModifiers: UInt32(modifiers))
    }

    var pillText: String { displayString }

}

private struct LegacyShortcut: Decodable {
    var keyCode: Int
    var modifiers: Int
}

struct Command: Codable, Identifiable, Equatable {
    var id = UUID()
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

enum Features { static let stayOnTop = false }

extension Command {
    var isHiddenFeature: Bool { special == .stayOnTop && !Features.stayOnTop }
}

enum Grid {
    static func size(_ axis: Axis) -> (cols: Int, rows: Int) { axis == .horizontal ? (24, 12) : (12, 24) }
    static func axis(of frame: CGRect) -> Axis { frame.height > frame.width ? .vertical : .horizontal }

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

enum GridEditor {
    static func key(_ c: Int, _ r: Int) -> Int { r * 100 + c }
    static func cells(_ segs: [GridRect]) -> Set<Int> {
        var s = Set<Int>()
        for g in segs { for r in g.y..<(g.y + g.h) { for c in g.x..<(g.x + g.w) { s.insert(key(c, r)) } } }
        return s
    }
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
