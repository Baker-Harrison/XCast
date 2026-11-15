import AppKit
import SwiftUI

/// Miniature screen with the command's target area filled, as shown in menus and lists.
enum CommandIcon {
    static func image(for cmd: Command, axis: Axis = .horizontal, size: NSSize = NSSize(width: 18, height: 12)) -> NSImage {
        let sz = axis == .horizontal ? size : NSSize(width: size.height, height: size.width)
        let img = NSImage(size: sz, flipped: true) { rect in
            let (cols, rows) = Grid.size(axis)
            // Template image: faint filled body, solid target area (drawn via alpha, tinted by the menu).
            NSColor.black.withAlphaComponent(0.38).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).fill()
            NSColor.black.setFill()
            let cw = rect.width / CGFloat(cols), rh = rect.height / CGFloat(rows)
            if cmd.kind == .special {
                let sym: String
                switch cmd.special {
                case .nextDisplay: sym = "▶"
                case .previousDisplay: sym = "◀"
                case .center: sym = "✕"
                case .restore: sym = "↺"
                default: sym = "•"
                }
                (sym as NSString).draw(at: NSPoint(x: rect.midX - 4.5, y: rect.midY - 6.5),
                                       withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: .heavy), .foregroundColor: NSColor.black])
            } else {
                for s in cmd.target {
                    NSBezierPath(roundedRect: CGRect(x: CGFloat(s.x) * cw, y: CGFloat(s.y) * rh, width: CGFloat(s.w) * cw, height: CGFloat(s.h) * rh).insetBy(dx: 0.2, dy: 0.2), xRadius: 2, yRadius: 2).fill()
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Light-on-grey miniature used in the dark green button popover.
    static func popoverImage(for cmd: Command, axis: Axis, enabled: Bool = true) -> NSImage {
        let size = axis == .horizontal ? NSSize(width: 20, height: 12) : NSSize(width: 12, height: 20)
        return NSImage(size: size, flipped: true) { rect in
            let (cols, rows) = Grid.size(axis)
            let a: CGFloat = enabled ? 1 : 0.35
            NSColor(white: 0.32, alpha: a).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).fill()
            NSColor(white: 0.93, alpha: a).setFill()
            let cw = rect.width / CGFloat(cols), rh = rect.height / CGFloat(rows)
            if cmd.kind == .special {
                let sym: String
                switch cmd.special { case .nextDisplay: sym = "▶"; case .previousDisplay: sym = "◀"; case .center: sym = "✕"; case .restore: sym = "↺"; default: sym = "•" }
                (sym as NSString).draw(at: NSPoint(x: rect.midX - 4, y: rect.midY - 6), withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: NSColor(white: 0.93, alpha: a)])
            } else {
                for s in cmd.target {
                    NSBezierPath(roundedRect: CGRect(x: CGFloat(s.x) * cw, y: CGFloat(s.y) * rh, width: CGFloat(s.w) * cw, height: CGFloat(s.h) * rh).insetBy(dx: 0.2, dy: 0.2), xRadius: 2, yRadius: 2).fill()
                }
            }
            return true
        }
    }
}

struct CommandIconView: View {
    let cmd: Command
    var axis: Axis = .horizontal
    var width: CGFloat = 22
    var body: some View {
        Image(nsImage: CommandIcon.image(for: cmd, axis: axis, size: NSSize(width: width, height: width * 0.62)))
            .renderingMode(.template)
    }
}
