import Accelerate
import AppKit
import CoreVideo
import IOSurface

enum WindowBackground {
    static func apply(to img: CGImage, padding: CGFloat = 80) -> CGImage? {
        let content = CGRect(origin: .zero, size: img.size)
        let doc = content.insetBy(dx: -padding, dy: -padding).integral
        guard let ctx = makeContext(width: Int(doc.width), height: Int(doc.height)) else { return nil }
        ctx.translateBy(x: 0, y: doc.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -doc.minX, y: -doc.minY)
        let colors = [
            NSColor(srgbRed: 0.42, green: 0.36, blue: 0.98, alpha: 1).cgColor,
            NSColor(srgbRed: 0.93, green: 0.36, blue: 0.70, alpha: 1).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: sRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: doc.minX, y: doc.minY), end: CGPoint(x: doc.maxX, y: doc.maxY),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        drawFlipped(ctx, img, in: content)
        return ctx.makeImage()
    }
}

final class AnnotationRenderer {
    let base: CGImage
    let surface: IOSurface?
    private var blurred: CGImage?
    private var pixelated: CGImage?

    init(base: CGImage) {
        if let (img, surf) = Self.surfaceBacked(base) {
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
            .width: w, .height: h, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA,
        ]) else { return nil }
        surf.lock(options: [], seed: nil)
        let bpr = surf.bytesPerRow, base = surf.baseAddress
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: sRGB(), bitmapInfo: bitmapInfo) else {
            surf.unlock(options: [], seed: nil)
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
        surf.unlock(options: [], seed: nil)
        let box = Unmanaged.passRetained(surf)
        guard let provider = CGDataProvider(dataInfo: box.toOpaque(), data: base, size: bpr * h, releaseData: { info, _, _ in
            if let info { Unmanaged<IOSurface>.fromOpaque(info).release() }
        }), let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr, space: sRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            box.release()
            return nil
        }
        return (img, surf)
    }

    var imageRect: CGRect { CGRect(origin: .zero, size: base.size) }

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
        var k = max(3, UInt32((sqrt(4 * sigma * sigma + 1)).rounded()))
        if k % 2 == 0 { k += 1 }
        var src = vImage_Buffer(data: data, height: vImagePixelCount(sh), width: vImagePixelCount(sw), rowBytes: ctx.bytesPerRow)
        guard let tmpData = malloc(ctx.bytesPerRow * sh) else { return nil }
        defer { free(tmpData) }
        var dst = vImage_Buffer(data: tmpData, height: src.height, width: src.width, rowBytes: ctx.bytesPerRow)
        for i in 0..<3 {
            if i % 2 == 0 { vImageBoxConvolve_ARGB8888(&src, &dst, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend)) }
            else { vImageBoxConvolve_ARGB8888(&dst, &src, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend)) }
        }
        memcpy(data, tmpData, ctx.bytesPerRow * sh)
        blurred = ctx.makeImage()
        return blurred
    }

    @MainActor
    func render(_ ctx: CGContext, annotations: [Annotation], content: CGRect, skipIndex: Int? = nil) {
        ctx.saveGState()
        ctx.clip(to: content)
        ctx.interpolationQuality = .high
        drawFlipped(ctx, base, in: imageRect)
        renderOverlay(ctx, annotations: annotations, doc: content, skip: skipIndex.map { [$0] } ?? [])
        ctx.restoreGState()
    }

    @MainActor
    func renderOverlay(_ ctx: CGContext, annotations: [Annotation], doc: CGRect, skip: Set<Int>) {
        for (i, a) in annotations.enumerated() where (a.tool == .blur || a.tool == .pixelate) && !skip.contains(i) {
            drawFiltered(a, ctx)
        }
        let spots = annotations.enumerated().filter { $0.element.tool == .spotlight && !skip.contains($0.offset) }.map(\.element)
        if !spots.isEmpty {
            ctx.saveGState()
            ctx.addRect(doc.union(imageRect).insetBy(dx: -10, dy: -10))
            for s in spots { ctx.addEllipse(in: s.rect) }
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
        for (i, a) in annotations.enumerated() where !skip.contains(i) { draw(a, ctx) }
    }

    @MainActor
    func drawSingle(_ a: Annotation, _ ctx: CGContext) {
        if a.tool == .blur || a.tool == .pixelate { drawFiltered(a, ctx) } else { draw(a, ctx) }
    }

    private func drawFiltered(_ a: Annotation, _ ctx: CGContext) {
        guard let f = filtered(a.tool) else { return }
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: a.rect, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.clip()
        ctx.interpolationQuality = a.tool == .pixelate ? .none : .high
        drawFlipped(ctx, f, in: imageRect)
        ctx.restoreGState()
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
            let r = a.rect, radius = min(a.lineWidth * 1.2, min(r.width, r.height) / 2)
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
            ctx.move(to: a.start); ctx.addLine(to: a.end); ctx.strokePath()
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
        case .blur, .pixelate, .spotlight, .select, .crop: break
        }
    }

    func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat) -> CGPath {
        let len = hypot(e.x - s.x, e.y - s.y)
        let p = CGMutablePath()
        guard len > 1 else { return p }
        let ux = (e.x - s.x) / len, uy = (e.y - s.y) / len, nx = -uy, ny = ux
        let headLen = min(len * 0.6, max(18, w * 5)), headW = headLen * 0.95
        let base = CGPoint(x: e.x - ux * headLen, y: e.y - uy * headLen)
        let neck = CGPoint(x: e.x - ux * headLen * 0.82, y: e.y - uy * headLen * 0.82)
        let tailW = max(1, w * 0.35), neckW = w * 1.1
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
        if pts.count < 3 { pts.dropFirst().forEach { p.addLine(to: $0) }; return p }
        for i in 1..<pts.count - 1 {
            p.addQuadCurve(to: CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2), control: pts[i])
        }
        p.addLine(to: pts[pts.count - 1])
        return p
    }
}
