import AppKit
import CoreImage

enum WindowBackground {
    static func apply(to img: CGImage, padding: CGFloat = 80) -> CGImage? {
        let content = CGRect(origin: .zero, size: img.size), doc = content.insetBy(dx: -padding, dy: -padding).integral
        guard let ctx = makeContext(width: Int(doc.width), height: Int(doc.height)) else { return nil }
        ctx.translateBy(x: 0, y: doc.height); ctx.scaleBy(x: 1, y: -1); ctx.translateBy(x: -doc.minX, y: -doc.minY)
        let colors = [NSColor(srgbRed: 0.42, green: 0.36, blue: 0.98, alpha: 1).cgColor, NSColor(srgbRed: 0.93, green: 0.36, blue: 0.70, alpha: 1).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: sRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: doc.minX, y: doc.minY), end: CGPoint(x: doc.maxX, y: doc.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        drawFlipped(ctx, img, in: content); return ctx.makeImage()
    }
}

final class AnnotationRenderer {
    let base: CGImage
    private var blurred: CGImage?, pixelated: CGImage?
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    init(base: CGImage) { self.base = base }
    var imageRect: CGRect { CGRect(origin: .zero, size: base.size) }

    func filtered(_ tool: Tool) -> CGImage? {
        if tool == .blur, let b = blurred { return b }
        if tool == .pixelate, let p = pixelated { return p }
        let w = CGFloat(base.width), h = CGFloat(base.height)
        if tool == .pixelate {
            let block = max(10, w / 90); pixelated = base.resized(to: CGSize(width: max(1, (w / block).rounded()), height: max(1, (h / block).rounded()))); return pixelated
        }
        let ci = CIImage(cgImage: base)
        blurred = Self.ciContext.createCGImage(ci.clampedToExtent().applyingGaussianBlur(sigma: Double(max(8, w / 120))).cropped(to: ci.extent), from: ci.extent)
        return blurred
    }

    @MainActor
    func render(_ ctx: CGContext, annotations: [Annotation], content: CGRect, skipIndex: Int? = nil) {
        ctx.saveGState(); defer { ctx.restoreGState() }
        ctx.clip(to: content); ctx.interpolationQuality = .high; drawFlipped(ctx, base, in: imageRect)
        for (i, a) in annotations.enumerated() where i != skipIndex && (a.tool == .blur || a.tool == .pixelate) {
            guard let f = filtered(a.tool) else { continue }
            ctx.saveGState(); ctx.addPath(CGPath(roundedRect: a.rect, cornerWidth: 4, cornerHeight: 4, transform: nil)); ctx.clip()
            ctx.interpolationQuality = a.tool == .pixelate ? .none : .high; drawFlipped(ctx, f, in: imageRect); ctx.restoreGState()
        }
        let spots = annotations.enumerated().compactMap { $0.offset != skipIndex && $0.element.tool == .spotlight ? $0.element : nil }
        if !spots.isEmpty {
            ctx.saveGState(); ctx.addRect(content.union(imageRect).insetBy(dx: -10, dy: -10)); spots.forEach { ctx.addEllipse(in: $0.rect) }
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor); ctx.fillPath(using: .evenOdd); ctx.restoreGState()
        }
        for (i, a) in annotations.enumerated() where i != skipIndex { draw(a, ctx) }
    }

    @MainActor
    private func draw(_ a: Annotation, _ ctx: CGContext) {
        ctx.saveGState(); defer { ctx.restoreGState() }
        ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setStrokeColor(a.color.cgColor); ctx.setFillColor(a.color.cgColor); ctx.setLineWidth(a.lineWidth)
        let shadow = NSColor.black.withAlphaComponent(0.25).cgColor
        switch a.tool {
        case .rect:
            ctx.setShadow(offset: .zero, blur: 3, color: shadow); let r = a.rect, rad = min(a.lineWidth * 1.2, min(r.width, r.height) / 2)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)); ctx.strokePath()
        case .filledRect:
            let r = a.rect; ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2), transform: nil)); ctx.fillPath()
        case .ellipse: ctx.setShadow(offset: .zero, blur: 3, color: shadow); ctx.strokeEllipse(in: a.rect)
        case .line: ctx.setShadow(offset: .zero, blur: 3, color: shadow); ctx.move(to: a.start); ctx.addLine(to: a.end); ctx.strokePath()
        case .arrow: ctx.setShadow(offset: .zero, blur: 3, color: shadow); ctx.addPath(arrowPath(from: a.start, to: a.end, width: a.lineWidth)); ctx.fillPath()
        case .pen, .highlighter:
            guard a.points.count > 1 else {
                if let p = a.points.first { let w = a.tool == .highlighter ? a.lineWidth * 4 : a.lineWidth; ctx.fillEllipse(in: CGRect(x: p.x - w / 2, y: p.y - w / 2, width: w, height: w)) }
                return
            }
            if a.tool == .highlighter { ctx.setStrokeColor(a.color.withAlphaComponent(0.4).cgColor); ctx.setLineWidth(a.lineWidth * 4); ctx.setBlendMode(.multiply); ctx.setLineCap(.square) }
            ctx.addPath(smoothPath(a.points)); ctx.strokePath()
        case .text: NSAttributedString(string: a.text, attributes: a.textAttributes).draw(at: a.start)
        case .counter:
            let r = a.counterRadius, c = CGRect(x: a.start.x - r, y: a.start.y - r, width: r * 2, height: r * 2)
            ctx.setShadow(offset: .zero, blur: 4, color: shadow); ctx.fillEllipse(in: c); ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(max(2, r * 0.12)); ctx.strokeEllipse(in: c.insetBy(dx: r * 0.06, dy: r * 0.06))
            let s = NSAttributedString(string: "\(a.number)", attributes: [.font: NSFont.systemFont(ofSize: r * 1.1, weight: .heavy), .foregroundColor: a.color.isLight ? NSColor.black : NSColor.white])
            let sz = s.size(); s.draw(at: CGPoint(x: a.start.x - sz.width / 2, y: a.start.y - sz.height / 2))
        case .blur, .pixelate, .spotlight, .select, .crop: break
        }
    }

    private func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat) -> CGPath {
        let len = hypot(e.x - s.x, e.y - s.y), p = CGMutablePath(); guard len > 1 else { return p }
        let ux = (e.x - s.x) / len, uy = (e.y - s.y) / len, nx = -uy, ny = ux
        let hl = min(len * 0.6, max(18, w * 5)), hw = hl * 0.95, tw = max(1, w * 0.35), nw = w * 1.1
        let base = CGPoint(x: e.x - ux * hl, y: e.y - uy * hl), neck = CGPoint(x: e.x - ux * hl * 0.82, y: e.y - uy * hl * 0.82)
        p.addLines(between: [
            CGPoint(x: s.x + nx * tw / 2, y: s.y + ny * tw / 2), CGPoint(x: neck.x + nx * nw / 2, y: neck.y + ny * nw / 2), CGPoint(x: base.x + nx * hw / 2, y: base.y + ny * hw / 2),
            e, CGPoint(x: base.x - nx * hw / 2, y: base.y - ny * hw / 2), CGPoint(x: neck.x - nx * nw / 2, y: neck.y - ny * nw / 2), CGPoint(x: s.x - nx * tw / 2, y: s.y - ny * tw / 2),
        ])
        p.closeSubpath(); return p
    }

    private func smoothPath(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); guard let first = pts.first else { return p }; p.move(to: first)
        if pts.count < 3 { pts.dropFirst().forEach { p.addLine(to: $0) }; return p }
        for i in 1..<pts.count - 1 { p.addQuadCurve(to: CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2), control: pts[i]) }
        p.addLine(to: pts[pts.count - 1]); return p
    }
}
