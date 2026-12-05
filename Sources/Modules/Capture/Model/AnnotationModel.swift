import AppKit

enum Tool: String, CaseIterable, Identifiable, Sendable {
    case select, arrow, line, rect, filledRect, ellipse, text, pen, highlighter, blur, pixelate, counter, spotlight, crop
    var id: String { rawValue }

    private var spec: (symbol: String, title: String, shortcut: String) {
        switch self {
        case .select: return ("cursorarrow", "Select & Move (V)", "v")
        case .arrow: return ("arrow.up.right", "Arrow (A)", "a")
        case .line: return ("line.diagonal", "Line (L)", "l")
        case .rect: return ("rectangle", "Rectangle (R)", "r")
        case .filledRect: return ("rectangle.fill", "Filled Rectangle (F)", "f")
        case .ellipse: return ("circle", "Ellipse (O)", "o")
        case .text: return ("textformat", "Text (T)", "t")
        case .pen: return ("scribble", "Pen (P)", "p")
        case .highlighter: return ("highlighter", "Highlighter (H)", "h")
        case .blur: return ("drop.halffull", "Blur (B)", "b")
        case .pixelate: return ("square.grid.3x3.fill", "Pixelate (X)", "x")
        case .counter: return ("1.circle.fill", "Counter (N)", "n")
        case .spotlight: return ("light.max", "Spotlight (S)", "s")
        case .crop: return ("crop", "Crop (C)", "c")
        }
    }

    var symbol: String { spec.symbol }
    var title: String { spec.title }
    var shortcut: String { spec.shortcut }
    var isTwoPoint: Bool { [.arrow, .line, .rect, .filledRect, .ellipse, .blur, .pixelate, .spotlight].contains(self) }
}

struct Annotation: Sendable, Equatable {
    var tool: Tool
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var color: NSColor
    var lineWidth: CGFloat
    var text: String = ""
    var fontSize: CGFloat = 28
    var number: Int = 0

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    var font: NSFont { .systemFont(ofSize: fontSize, weight: .bold) }

    var textAttributes: [NSAttributedString.Key: Any] {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        return [.font: font, .foregroundColor: color, .shadow: shadow]
    }

    var counterRadius: CGFloat { max(14, fontSize * 0.62) }

    var bounds: CGRect {
        switch tool {
        case .pen, .highlighter:
            guard let f = points.first else { return .zero }
            var r = CGRect(origin: f, size: .zero)
            for p in points { r = r.union(CGRect(origin: p, size: .zero)) }
            let w = tool == .highlighter ? lineWidth * 4 : lineWidth
            return r.insetBy(dx: -w / 2, dy: -w / 2)
        case .text:
            return CGRect(origin: start, size: NSAttributedString(string: text.isEmpty ? " " : text, attributes: textAttributes).size())
        case .counter:
            let r = counterRadius
            return CGRect(x: start.x - r, y: start.y - r, width: r * 2, height: r * 2)
        case .arrow, .line:
            return rect.insetBy(dx: -lineWidth * 3, dy: -lineWidth * 3)
        default:
            return rect.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        }
    }

    mutating func offset(_ dx: CGFloat, _ dy: CGFloat) {
        start.x += dx; start.y += dy
        end.x += dx; end.y += dy
        points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch tool {
        case .arrow, .line:
            return distance(p, segA: start, segB: end) < max(tolerance, lineWidth * 1.5)
        case .pen, .highlighter:
            return (1..<max(points.count, 1)).contains { distance(p, segA: points[$0 - 1], segB: points[$0]) < max(tolerance, lineWidth * 2) }
        case .rect, .ellipse:
            let r = rect
            return (r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !r.insetBy(dx: tolerance + lineWidth, dy: tolerance + lineWidth).contains(p))
                || ((r.width < 30 || r.height < 30) && r.contains(p))
        default:
            return bounds.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(p)
        }
    }
}

func distance(_ p: CGPoint, segA a: CGPoint, segB b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
    if len2 == 0 { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) > 0.7
    }
}
