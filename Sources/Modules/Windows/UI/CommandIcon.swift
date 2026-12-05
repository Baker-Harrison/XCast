import AppKit

@MainActor
enum CommandIcon {
    private struct CacheKey: Hashable {
        let kind: CommandKind, special: SpecialType?, target: [GridRect], axis: Axis
        let width: Int, height: Int, template: Bool, enabled: Bool
    }

    private static var cache: [CacheKey: NSImage] = [:]

    static func image(for cmd: Command, axis: Axis = .horizontal, size: NSSize = NSSize(width: 18, height: 12)) -> NSImage {
        render(cmd: cmd, axis: axis, size: size, template: true, enabled: true)
    }

    static func popoverImage(for cmd: Command, axis: Axis, enabled: Bool = true) -> NSImage {
        render(cmd: cmd, axis: axis, size: NSSize(width: 20, height: 12), template: false, enabled: enabled)
    }

    private static func render(cmd: Command, axis: Axis, size: NSSize, template: Bool, enabled: Bool) -> NSImage {
        let sz = axis == .horizontal ? size : NSSize(width: size.height, height: size.width)
        let key = CacheKey(kind: cmd.kind, special: cmd.special, target: cmd.target, axis: axis,
                           width: Int(sz.width), height: Int(sz.height), template: template, enabled: enabled)
        if let cached = cache[key] { return cached }
        let alpha: CGFloat = enabled ? 1 : 0.35
        let bg = template ? NSColor.black.withAlphaComponent(0.38) : NSColor(white: 0.32, alpha: alpha)
        let fg = template ? NSColor.black : NSColor(white: 0.93, alpha: alpha)
        let img = NSImage(size: sz, flipped: true) { rect in
            let (cols, rows) = Grid.size(axis)
            bg.setFill(); NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).fill()
            fg.setFill()
            let cw = rect.width / CGFloat(cols), rh = rect.height / CGFloat(rows)
            if cmd.kind == .special {
                let sym = switch cmd.special { case .nextDisplay: "▶"; case .previousDisplay: "◀"; case .center: "✕"; case .restore: "↺"; default: "•" }
                let point = template ? NSPoint(x: rect.midX - 4.5, y: rect.midY - 6.5) : NSPoint(x: rect.midX - 4, y: rect.midY - 6)
                (sym as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: template ? .heavy : .bold), .foregroundColor: fg])
            } else {
                for s in cmd.target {
                    NSBezierPath(roundedRect: CGRect(x: CGFloat(s.x) * cw, y: CGFloat(s.y) * rh, width: CGFloat(s.w) * cw, height: CGFloat(s.h) * rh).insetBy(dx: 0.2, dy: 0.2),
                                 xRadius: 2, yRadius: 2).fill()
                }
            }
            return true
        }
        if cache.count >= 128 { cache.removeAll() }
        img.isTemplate = template; cache[key] = img; return img
    }
}
