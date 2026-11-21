import AppKit
import Foundation

enum CaptureError: Error, LocalizedError, Sendable {
    case noDisplay, noWindow, failed(String)
    var errorDescription: String? {
        switch self {
        case .noDisplay: return "Display not found"
        case .noWindow: return "Window not found"
        case .failed(let s): return s
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    func cgGlobalRect(fromLocal r: CGRect) -> CGRect {
        let topY = NSScreen.primaryHeight - frame.maxY
        return CGRect(x: frame.minX + r.minX, y: topY + r.minY, width: r.width, height: r.height)
    }
    func localRect(fromCGGlobal r: CGRect) -> CGRect {
        let topY = NSScreen.primaryHeight - frame.maxY
        return CGRect(x: r.minX - frame.minX, y: r.minY - topY, width: r.width, height: r.height)
    }
    func cocoaRect(fromLocal r: CGRect) -> CGRect {
        CGRect(x: frame.minX + r.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
    }
    static func under(_ p: NSPoint = NSEvent.mouseLocation) -> NSScreen {
        screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? screens[0]
    }
    static func with(displayID: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == displayID }
    }
}

func sRGB() -> CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

func makeContext(width: Int, height: Int) -> CGContext? {
    CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8, bytesPerRow: 0,
              space: sRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }
    func nsImage(scale: CGFloat = 1) -> NSImage {
        NSImage(cgImage: self, size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale))
    }
    func resized(to s: CGSize) -> CGImage? {
        guard let ctx = makeContext(width: Int(s.width), height: Int(s.height)) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(self, in: CGRect(origin: .zero, size: s))
        return ctx.makeImage()
    }
    func flattened(_ color: CGColor = .white) -> CGImage {
        guard let ctx = makeContext(width: width, height: height) else { return self }
        ctx.setFillColor(color)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.draw(self, in: CGRect(origin: .zero, size: size))
        return ctx.makeImage() ?? self
    }
}

extension NSImage {
    var cg: CGImage? {
        var r = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &r, context: nil, hints: nil)
    }
}

func drawFlipped(_ ctx: CGContext, _ img: CGImage, in rect: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

func formatDuration(_ t: TimeInterval) -> String {
    let s = Int(t)
    return String(format: "%02d:%02d", s / 60, s % 60)
}
