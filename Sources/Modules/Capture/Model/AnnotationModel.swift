import AppKit

enum Tool: String, CaseIterable, Identifiable, Sendable {
    case select, arrow, line, rect, filledRect, ellipse, text, pen, highlighter, blur, pixelate, counter, spotlight, crop
    var id: String { rawValue }
    var spec: (symbol: String, title: String, shortcut: String) {
        switch self {
        case .select: ("cursorarrow", "Select & Move (V)", "v")
        case .arrow: ("arrow.up.right", "Arrow (A)", "a")
        case .line: ("line.diagonal", "Line (L)", "l")
        case .rect: ("rectangle", "Rectangle (R)", "r")
        case .filledRect: ("rectangle.fill", "Filled Rectangle (F)", "f")
        case .ellipse: ("circle", "Ellipse (O)", "o")
        case .text: ("textformat", "Text (T)", "t")
        case .pen: ("scribble", "Pen (P)", "p")
        case .highlighter: ("highlighter", "Highlighter (H)", "h")
        case .blur: ("drop.halffull", "Blur (B)", "b")
        case .pixelate: ("square.grid.3x3.fill", "Pixelate (X)", "x")
        case .counter: ("1.circle.fill", "Counter (N)", "n")
        case .spotlight: ("light.max", "Spotlight (S)", "s")
        case .crop: ("crop", "Crop (C)", "c")
        }
    }
    var isTwoPoint: Bool { [.arrow, .line, .rect, .filledRect, .ellipse, .blur, .pixelate, .spotlight].contains(self) }
}

struct Annotation: Sendable, Equatable {
    var tool: Tool, start: CGPoint, end: CGPoint, points: [CGPoint] = []
    var color: NSColor, lineWidth: CGFloat, text = "", fontSize: CGFloat = 28, number = 0
    var rect: CGRect { CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)) }
    var counterRadius: CGFloat { max(14, fontSize * 0.62) }
    var textAttributes: [NSAttributedString.Key: Any] {
        let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.35); s.shadowBlurRadius = 2; s.shadowOffset = NSSize(width: 0, height: -1)
        return [.font: NSFont.systemFont(ofSize: fontSize, weight: .bold), .foregroundColor: color, .shadow: s]
    }
    var bounds: CGRect {
        switch tool {
        case .pen, .highlighter:
            guard let f = points.first else { return .zero }
            let w = tool == .highlighter ? lineWidth * 4 : lineWidth
            return points.reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -w / 2, dy: -w / 2)
        case .text: return CGRect(origin: start, size: NSAttributedString(string: text.isEmpty ? " " : text, attributes: textAttributes).size())
        case .counter: let r = counterRadius; return CGRect(x: start.x - r, y: start.y - r, width: r * 2, height: r * 2)
        case .arrow, .line: return rect.insetBy(dx: -lineWidth * 3, dy: -lineWidth * 3)
        default: return rect.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        }
    }
    mutating func offset(_ dx: CGFloat, _ dy: CGFloat) {
        start.x += dx; start.y += dy; end.x += dx; end.y += dy
        points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }
    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch tool {
        case .arrow, .line: return distance(p, start, end) < max(tolerance, lineWidth * 1.5)
        case .pen, .highlighter: return (1..<max(points.count, 1)).contains { distance(p, points[$0 - 1], points[$0]) < max(tolerance, lineWidth * 2) }
        case .rect, .ellipse:
            let r = rect
            return (r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !r.insetBy(dx: tolerance + lineWidth, dy: tolerance + lineWidth).contains(p)) || ((r.width < 30 || r.height < 30) && r.contains(p))
        default: return bounds.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(p)
        }
    }
}

func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
    if len2 == 0 { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.7
    }
}
