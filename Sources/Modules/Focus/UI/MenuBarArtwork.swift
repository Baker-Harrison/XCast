import AppKit

@MainActor
enum MenuBarArtwork {
    private static let normal = render(overtime: false)
    private static let late = render(overtime: true)

    static func image(overtime: Bool) -> NSImage { overtime ? late : normal }

    private static func render(overtime: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let center = NSPoint(x: 9, y: 9)
            if overtime {
                NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 14, height: 14)).fill()
                NSColor.white.setStroke()
                let hand = NSBezierPath()
                hand.lineWidth = 1.4
                hand.lineCapStyle = .round
                hand.move(to: center)
                hand.line(to: NSPoint(x: center.x + 4.2, y: center.y + 2.4))
                hand.stroke()
                return true
            }
            let radius: CGFloat = 7.2
            for index in 0..<12 {
                let angle = CGFloat(index) / 12 * .pi * 2 - .pi / 2
                let inner = radius - 2.1
                let tick = NSBezierPath()
                tick.lineWidth = 1
                tick.lineCapStyle = .round
                tick.move(to: NSPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                tick.line(to: NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
                tick.stroke()
            }
            let hand = NSBezierPath()
            hand.lineWidth = 1.6
            hand.lineCapStyle = .round
            hand.move(to: center)
            let angle = -CGFloat.pi / 6
            hand.line(to: NSPoint(x: center.x + cos(angle) * 5.2, y: center.y + sin(angle) * 5.2))
            hand.stroke()
            NSBezierPath(ovalIn: NSRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6)).fill()
            return true
        }
        image.isTemplate = !overtime
        return image
    }
}
