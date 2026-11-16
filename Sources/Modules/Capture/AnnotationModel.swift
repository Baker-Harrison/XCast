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

// MARK: - Background tool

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

struct BackgroundSettings: Equatable, Sendable {
    var enabled = false
    var padding: CGFloat = 80
    var fill: BGFill = .gradient(0)
    var cornerRadius: CGFloat = 16
    var shadow = true
    var aspect: BGAspect = .auto

    static let gradients: [(NSColor, NSColor)] = [
        (NSColor(srgbRed: 0.42, green: 0.36, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.93, green: 0.36, blue: 0.70, alpha: 1)),
        (NSColor(srgbRed: 0.07, green: 0.60, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.27, green: 0.89, blue: 0.80, alpha: 1)),
        (NSColor(srgbRed: 0.99, green: 0.55, blue: 0.25, alpha: 1), NSColor(srgbRed: 0.98, green: 0.25, blue: 0.42, alpha: 1)),
        (NSColor(srgbRed: 0.18, green: 0.80, blue: 0.44, alpha: 1), NSColor(srgbRed: 0.98, green: 0.88, blue: 0.29, alpha: 1)),
        (NSColor(srgbRed: 0.10, green: 0.11, blue: 0.20, alpha: 1), NSColor(srgbRed: 0.33, green: 0.25, blue: 0.55, alpha: 1)),
        (NSColor(srgbRed: 0.98, green: 0.82, blue: 0.76, alpha: 1), NSColor(srgbRed: 0.75, green: 0.80, blue: 0.99, alpha: 1)),
        (NSColor(srgbRed: 0.55, green: 0.10, blue: 0.85, alpha: 1), NSColor(srgbRed: 0.10, green: 0.75, blue: 0.95, alpha: 1)),
        (NSColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1), NSColor(srgbRed: 0.62, green: 0.64, blue: 0.68, alpha: 1)),
    ]
    static let solids: [NSColor] = [.white, NSColor(white: 0.12, alpha: 1), .systemBlue, .systemPink, .systemYellow, .systemGreen]
}

enum BackgroundRenderer {
    @MainActor static var wallpaperCache: CGImage?

    /// Document rect in image coordinates for a given content rect.
    static func documentRect(content: CGRect, bg: BackgroundSettings) -> CGRect {
        guard bg.enabled else { return content }
        var r = content.insetBy(dx: -bg.padding, dy: -bg.padding)
        if let ratio = bg.aspect.ratio {
            let cur = r.width / r.height
            if cur < ratio {
                let w = r.height * ratio
                r = r.insetBy(dx: -(w - r.width) / 2, dy: 0)
            } else {
                let h = r.width / ratio
                r = r.insetBy(dx: 0, dy: -(h - r.height) / 2)
            }
        }
        return r.integral
    }

    @MainActor
    static func wallpaper() -> CGImage? {
        if let w = wallpaperCache { return w }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        if let u = NSWorkspace.shared.desktopImageURL(for: screen), let img = ImageExport.load(u) {
            wallpaperCache = img
        }
        return wallpaperCache
    }

    /// Draws the background into `doc` (flipped context, image coordinates).
    static func drawBackground(_ ctx: CGContext, doc: CGRect, bg: BackgroundSettings, wallpaper: CGImage?) {
        switch bg.fill {
        case .transparent: break
        case .solid(let i):
            ctx.setFillColor(BackgroundSettings.solids[i % BackgroundSettings.solids.count].cgColor)
            ctx.fill(doc)
        case .gradient(let i):
            let (a, b) = BackgroundSettings.gradients[i % BackgroundSettings.gradients.count]
            if let g = CGGradient(colorsSpace: sRGB(), colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1]) {
                ctx.saveGState()
                ctx.clip(to: doc)
                ctx.drawLinearGradient(g, start: CGPoint(x: doc.minX, y: doc.minY), end: CGPoint(x: doc.maxX, y: doc.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.restoreGState()
            }
        case .wallpaper:
            if let w = wallpaper {
                let s = max(doc.width / CGFloat(w.width), doc.height / CGFloat(w.height))
                let size = CGSize(width: CGFloat(w.width) * s, height: CGFloat(w.height) * s)
                ctx.saveGState()
                ctx.clip(to: doc)
                drawFlipped(ctx, w, in: CGRect(x: doc.midX - size.width / 2, y: doc.midY - size.height / 2, width: size.width, height: size.height))
                ctx.restoreGState()
            } else {
                ctx.setFillColor(NSColor.gray.cgColor)
                ctx.fill(doc)
            }
        }
    }

    /// Applies background to a finished image (used for auto-background on window captures).
    @MainActor
    static func apply(_ bg: BackgroundSettings, to img: CGImage) -> CGImage? {
        let content = CGRect(origin: .zero, size: img.size)
        let doc = documentRect(content: content, bg: bg)
        guard let ctx = makeContext(width: Int(doc.width), height: Int(doc.height)) else { return nil }
        ctx.translateBy(x: 0, y: doc.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -doc.minX, y: -doc.minY)
        drawBackground(ctx, doc: doc, bg: bg, wallpaper: bg.fill == .wallpaper ? wallpaper() : nil)
        drawFlipped(ctx, img, in: content)
        return ctx.makeImage()
    }
}

// MARK: - Document renderer

final class AnnotationRenderer {
    let base: CGImage
    /// When available, the pixels live in one IOSurface shared by the GPU layer and CPU rendering
    /// (unified memory), instead of a CPU bitmap plus Core Animation's own copy.
    let surface: IOSurface?
    private var blurred: CGImage?
    private var pixelated: CGImage?

    init(base: CGImage) {
        if let (img, surf) = AnnotationRenderer.surfaceBacked(base) {
            self.base = img
            self.surface = surf
        } else {
            self.base = base
            self.surface = nil
        }
    }

    private static func surfaceBacked(_ src: CGImage) -> (CGImage, IOSurface)? {
        let w = src.width, h = src.height
        guard w > 0, h > 0, let surf = IOSurface(properties: [
            .width: w, .height: h, .bytesPerElement: 4,
            .pixelFormat: kCVPixelFormatType_32BGRA,
        ]) else { return nil }
        surf.lock(options: [], seed: nil)
        let bpr = surf.bytesPerRow
        let base = surf.baseAddress
        guard let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: sRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            surf.unlock(options: [], seed: nil)
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
        surf.unlock(options: [], seed: nil)
        // A CGImage that reads the surface's memory directly (no copy); the provider keeps the surface alive.
        let box = Unmanaged.passRetained(surf)
        guard let provider = CGDataProvider(dataInfo: box.toOpaque(), data: base, size: bpr * h, releaseData: { info, _, _ in
            if let info { Unmanaged<IOSurface>.fromOpaque(info).release() }
        }), let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr, space: sRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                              provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            box.release()
            return nil
        }
        return (img, surf)
    }

    var imageRect: CGRect { CGRect(origin: .zero, size: base.size) }

    /// Low-resolution filtered copies of the base image. Pixelate = block-averaged image drawn with nearest
    /// neighbour; blur = 1/8-scale image box-blurred 3x (≈ gaussian) drawn with smooth upscaling.
    /// Both are ~1/64 of the full image's memory and need no CoreImage/Metal context.
    func filtered(_ tool: Tool) -> CGImage? {
        if tool == .blur, let b = blurred { return b }
        if tool == .pixelate, let p = pixelated { return p }
        let w = CGFloat(base.width), h = CGFloat(base.height)
        if tool == .pixelate {
            let block = max(10, w / 90)
            let small = base.resized(to: CGSize(width: max(1, (w / block).rounded()), height: max(1, (h / block).rounded())))
            pixelated = small
            return small
        }
        let factor: CGFloat = 8
        let sw = max(1, Int(w / factor)), sh = max(1, Int(h / factor))
        guard let ctx = makeContext(width: sw, height: sh), let data = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        let sigma = max(8, w / 120) / factor
        var k = UInt32((sqrt(4 * sigma * sigma + 1)).rounded())
        if k % 2 == 0 { k += 1 }
        k = max(3, k)
        var src = vImage_Buffer(data: data, height: vImagePixelCount(sh), width: vImagePixelCount(sw), rowBytes: ctx.bytesPerRow)
        guard let tmpData = malloc(ctx.bytesPerRow * sh) else { return nil }
        defer { free(tmpData) }
        var dst = vImage_Buffer(data: tmpData, height: src.height, width: src.width, rowBytes: ctx.bytesPerRow)
        for i in 0..<3 {
            if i % 2 == 0 {
                vImageBoxConvolve_ARGB8888(&src, &dst, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend))
            } else {
                vImageBoxConvolve_ARGB8888(&dst, &src, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend))
            }
        }
        memcpy(data, tmpData, ctx.bytesPerRow * sh) // 3 passes end in dst
        blurred = ctx.makeImage()
        return blurred
    }

    /// Renders the whole document (export path). Requires a flipped NSGraphicsContext to be current (for text).
    @MainActor
    func render(_ ctx: CGContext, annotations: [Annotation], content: CGRect, bg: BackgroundSettings, skipIndex: Int? = nil) {
        let doc = BackgroundRenderer.documentRect(content: content, bg: bg)
        ctx.saveGState()
        if bg.enabled {
            BackgroundRenderer.drawBackground(ctx, doc: doc, bg: bg, wallpaper: bg.fill == .wallpaper ? BackgroundRenderer.wallpaper() : nil)
            let radius = min(bg.cornerRadius, min(content.width, content.height) / 2)
            let path = CGPath(roundedRect: content, cornerWidth: radius, cornerHeight: radius, transform: nil)
            if bg.shadow {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: max(20, bg.padding * 0.4), color: NSColor.black.withAlphaComponent(0.45).cgColor)
                ctx.addPath(path)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.addPath(path)
            ctx.clip()
        } else {
            ctx.clip(to: content)
        }
        ctx.interpolationQuality = .high
        drawFlipped(ctx, base, in: imageRect)
        renderOverlay(ctx, annotations: annotations, doc: doc, skip: skipIndex.map { [$0] } ?? [])
        ctx.restoreGState()
    }

    /// Everything above the base image: blur/pixelate patches, spotlight dimming, shapes and text.
    @MainActor
    func renderOverlay(_ ctx: CGContext, annotations: [Annotation], doc: CGRect, skip: Set<Int>) {
        for (i, a) in annotations.enumerated() where (a.tool == .blur || a.tool == .pixelate) && !skip.contains(i) {
            guard let f = filtered(a.tool) else { continue }
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: a.rect, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.clip()
            ctx.interpolationQuality = a.tool == .pixelate ? .none : .high
            drawFlipped(ctx, f, in: imageRect)
            ctx.restoreGState()
        }
        let spots = annotations.enumerated().filter { $0.element.tool == .spotlight && !skip.contains($0.offset) }.map { $0.element }
        if !spots.isEmpty {
            ctx.saveGState()
            ctx.addRect(doc.union(imageRect).insetBy(dx: -10, dy: -10))
            for s in spots { ctx.addEllipse(in: s.rect) }
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
        for (i, a) in annotations.enumerated() where !skip.contains(i) {
            draw(a, ctx)
        }
    }

    /// Draws a single annotation including blur/pixelate patches (used by the live drag layer).
    @MainActor
    func drawSingle(_ a: Annotation, _ ctx: CGContext) {
        if a.tool == .blur || a.tool == .pixelate {
            guard let f = filtered(a.tool) else { return }
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: a.rect, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.clip()
            ctx.interpolationQuality = a.tool == .pixelate ? .none : .high
            drawFlipped(ctx, f, in: imageRect)
            ctx.restoreGState()
        } else {
            draw(a, ctx)
        }
    }

    @MainActor
    func draw(_ a: Annotation, _ ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(a.color.cgColor)
        ctx.setFillColor(a.color.cgColor)
        ctx.setLineWidth(a.lineWidth)
        let shadowColor = NSColor.black.withAlphaComponent(0.25).cgColor
        switch a.tool {
        case .rect:
            ctx.setShadow(offset: .zero, blur: 3, color: shadowColor)
            let r = a.rect
            let radius = min(a.lineWidth * 1.2, min(r.width, r.height) / 2)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.strokePath()
        case .filledRect:
            let r = a.rect
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2), transform: nil))
            ctx.fillPath()
        case .ellipse:
            ctx.setShadow(offset: .zero, blur: 3, color: shadowColor)
            ctx.strokeEllipse(in: a.rect)
        case .line:
            ctx.setShadow(offset: .zero, blur: 3, color: shadowColor)
            ctx.move(to: a.start)
            ctx.addLine(to: a.end)
            ctx.strokePath()
        case .arrow:
            ctx.setShadow(offset: .zero, blur: 3, color: shadowColor)
            ctx.addPath(arrowPath(from: a.start, to: a.end, width: a.lineWidth))
            ctx.fillPath()
        case .pen, .highlighter:
            guard a.points.count > 1 else {
                if let p = a.points.first {
                    let w = a.tool == .highlighter ? a.lineWidth * 4 : a.lineWidth
                    ctx.fillEllipse(in: CGRect(x: p.x - w / 2, y: p.y - w / 2, width: w, height: w))
                }
                return
            }
            if a.tool == .highlighter {
                ctx.setStrokeColor(a.color.withAlphaComponent(0.4).cgColor)
                ctx.setLineWidth(a.lineWidth * 4)
                ctx.setBlendMode(.multiply)
                ctx.setLineCap(.square)
            }
            ctx.addPath(smoothPath(a.points))
            ctx.strokePath()
        case .text:
            NSAttributedString(string: a.text, attributes: a.textAttributes).draw(at: a.start)
        case .counter:
            let r = a.counterRadius
            let c = CGRect(x: a.start.x - r, y: a.start.y - r, width: r * 2, height: r * 2)
            ctx.setShadow(offset: .zero, blur: 4, color: shadowColor)
            ctx.fillEllipse(in: c)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(max(2, r * 0.12))
            ctx.strokeEllipse(in: c.insetBy(dx: r * 0.06, dy: r * 0.06))
            let s = NSAttributedString(string: "\(a.number)", attributes: [
                .font: NSFont.systemFont(ofSize: r * 1.1, weight: .heavy),
                .foregroundColor: a.color.isLight ? NSColor.black : NSColor.white,
            ])
            let sz = s.size()
            s.draw(at: CGPoint(x: a.start.x - sz.width / 2, y: a.start.y - sz.height / 2))
        case .blur, .pixelate, .spotlight, .select, .crop:
            break
        }
    }

    func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat) -> CGPath {
        let len = hypot(e.x - s.x, e.y - s.y)
        let p = CGMutablePath()
        guard len > 1 else { return p }
        let ux = (e.x - s.x) / len, uy = (e.y - s.y) / len
        let nx = -uy, ny = ux
        let headLen = min(len * 0.6, max(18, w * 5))
        let headW = headLen * 0.95
        let base = CGPoint(x: e.x - ux * headLen, y: e.y - uy * headLen)
        let neck = CGPoint(x: e.x - ux * headLen * 0.82, y: e.y - uy * headLen * 0.82)
        let tailW = max(1, w * 0.35)
        let neckW = w * 1.1
        p.move(to: CGPoint(x: s.x + nx * tailW / 2, y: s.y + ny * tailW / 2))
        p.addLine(to: CGPoint(x: neck.x + nx * neckW / 2, y: neck.y + ny * neckW / 2))
        p.addLine(to: CGPoint(x: base.x + nx * headW / 2, y: base.y + ny * headW / 2))
        p.addLine(to: e)
        p.addLine(to: CGPoint(x: base.x - nx * headW / 2, y: base.y - ny * headW / 2))
        p.addLine(to: CGPoint(x: neck.x - nx * neckW / 2, y: neck.y - ny * neckW / 2))
        p.addLine(to: CGPoint(x: s.x - nx * tailW / 2, y: s.y - ny * tailW / 2))
        p.closeSubpath()
        return p
    }

    func smoothPath(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard let first = pts.first else { return p }
        p.move(to: first)
        if pts.count < 3 {
            pts.dropFirst().forEach { p.addLine(to: $0) }
            return p
        }
        for i in 1..<pts.count - 1 {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i])
        }
        p.addLine(to: pts[pts.count - 1])
        return p
    }
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) > 0.7
    }
}
