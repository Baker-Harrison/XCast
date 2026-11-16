import AppKit
import Accelerate
import IOSurface
import CoreVideo

enum Tool: String, CaseIterable, Identifiable, Sendable {
    case select, arrow, line, rect, filledRect, ellipse, text, pen, highlighter, blur, pixelate, counter, spotlight, crop
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rect: return "rectangle"
        case .filledRect: return "rectangle.fill"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .pen: return "scribble"
        case .highlighter: return "highlighter"
        case .blur: return "drop.halffull"
        case .pixelate: return "square.grid.3x3.fill"
        case .counter: return "1.circle.fill"
        case .spotlight: return "light.max"
        case .crop: return "crop"
        }
    }

    var title: String {
        switch self {
        case .select: return "Select & Move (V)"
        case .arrow: return "Arrow (A)"
        case .line: return "Line (L)"
        case .rect: return "Rectangle (R)"
        case .filledRect: return "Filled Rectangle (F)"
        case .ellipse: return "Ellipse (O)"
        case .text: return "Text (T)"
        case .pen: return "Pen (P)"
        case .highlighter: return "Highlighter (H)"
        case .blur: return "Blur (B)"
        case .pixelate: return "Pixelate (X)"
        case .counter: return "Counter (N)"
        case .spotlight: return "Spotlight (S)"
        case .crop: return "Crop (C)"
        }
    }

    var shortcut: String {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .line: return "l"
        case .rect: return "r"
        case .filledRect: return "f"
        case .ellipse: return "o"
        case .text: return "t"
        case .pen: return "p"
        case .highlighter: return "h"
        case .blur: return "b"
        case .pixelate: return "x"
        case .counter: return "n"
        case .spotlight: return "s"
        case .crop: return "c"
        }
    }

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
            let s = NSAttributedString(string: text.isEmpty ? " " : text, attributes: textAttributes).size()
            return CGRect(origin: start, size: s)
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
            for i in 1..<max(points.count, 1) where distance(p, segA: points[i - 1], segB: points[i]) < max(tolerance, lineWidth * 2) { return true }
            return false
        case .rect, .ellipse:
            let r = rect
            return r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !r.insetBy(dx: tolerance + lineWidth, dy: tolerance + lineWidth).contains(p) || (r.width < 30 || r.height < 30) && r.contains(p)
        default:
            return bounds.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(p)
        }
    }
}

func distance(_ p: CGPoint, segA a: CGPoint, segB b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let len2 = dx * dx + dy * dy
    if len2 == 0 { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

enum BGFill: Hashable, Sendable {
    case gradient(Int), solid(Int), wallpaper, transparent
}

enum BGAspect: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto", square = "1:1", fourThree = "4:3", sixteenNine = "16:9", sixteenTen = "16:10", nineSixteen = "9:16"
    var id: String { rawValue }
    var ratio: CGFloat? {
        switch self {
        case .auto: return nil
        case .square: return 1
        case .fourThree: return 4.0 / 3
        case .sixteenNine: return 16.0 / 9
        case .sixteenTen: return 16.0 / 10
        case .nineSixteen: return 9.0 / 16
        }
    }
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) > 0.7
    }
}
