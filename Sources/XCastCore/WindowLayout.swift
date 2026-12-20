import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum WindowPosition: String, CaseIterable, Codable {
    case leftHalf, rightHalf, topHalf, bottomHalf, topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds, maximize, almostMaximize, maximizeHeight, center, reasonableSize

    public var title: String {
        var out = ""
        for ch in rawValue { out += (ch.isUppercase ? " " : "") + (out.isEmpty ? ch.uppercased() : String(ch)) }
        return out
    }

    public var symbolName: String {
        switch self {
        case .leftHalf: "rectangle.lefthalf.filled"; case .rightHalf: "rectangle.righthalf.filled"
        case .topHalf: "rectangle.tophalf.filled"; case .bottomHalf: "rectangle.bottomhalf.filled"
        case .topLeftQuarter: "rectangle.inset.topleft.filled"; case .topRightQuarter: "rectangle.inset.topright.filled"
        case .bottomLeftQuarter: "rectangle.inset.bottomleft.filled"; case .bottomRightQuarter: "rectangle.inset.bottomright.filled"
        case .firstThird, .firstTwoThirds: "rectangle.leadingthird.inset.filled"; case .lastThird, .lastTwoThirds: "rectangle.trailingthird.inset.filled"
        case .centerThird, .almostMaximize, .center: "rectangle.center.inset.filled"; case .maximize: "rectangle.inset.filled"
        case .maximizeHeight: "arrow.up.and.down.square"; case .reasonableSize: "rectangle.and.arrow.up.right.and.arrow.down.left"
        }
    }

    public func frame(in visible: CGRect, current: CGRect) -> CGRect {
        let x = visible.minX, y = visible.minY, w = visible.width, h = visible.height
        let hw = (w / 2).rounded(.down), hh = (h / 2).rounded(.down), tw = (w / 3).rounded(.down)
        let r: (CGFloat, CGFloat, CGFloat, CGFloat) -> CGRect = { CGRect(x: x + $0, y: y + $1, width: $2, height: $3) }
        let centered: (CGFloat, CGFloat) -> CGRect = { r(((w - $0) / 2).rounded(), ((h - $1) / 2).rounded(), $0, $1) }
        switch self {
        case .leftHalf: return r(0, 0, hw, h); case .rightHalf: return r(w - hw, 0, hw, h)
        case .topHalf: return r(0, 0, w, hh); case .bottomHalf: return r(0, h - hh, w, hh)
        case .topLeftQuarter: return r(0, 0, hw, hh); case .topRightQuarter: return r(w - hw, 0, hw, hh)
        case .bottomLeftQuarter: return r(0, h - hh, hw, hh); case .bottomRightQuarter: return r(w - hw, h - hh, hw, hh)
        case .firstThird: return r(0, 0, tw, h); case .centerThird: return r(tw, 0, tw, h); case .lastThird: return r(w - tw, 0, tw, h)
        case .firstTwoThirds: return r(0, 0, w - tw, h); case .lastTwoThirds: return r(tw, 0, w - tw, h); case .maximize: return visible
        case .almostMaximize: return centered((w * 0.9).rounded(), (h * 0.9).rounded())
        case .maximizeHeight: return CGRect(x: current.minX, y: y, width: min(current.width, w), height: h)
        case .center: return centered(min(current.width, w), min(current.height, h))
        case .reasonableSize: return centered(min(w, max(800, (w * 0.6).rounded())), min(h, max(600, (h * 0.7).rounded())))
        }
    }

    public static func move(_ current: CGRect, from: CGRect, to: CGRect) -> CGRect {
        guard from.width > 0, from.height > 0 else { return current }
        let w = min(current.width, to.width), h = min(current.height, to.height)
        let x = min(max(to.minX + (current.minX - from.minX) / from.width * to.width, to.minX), to.maxX - w)
        let y = min(max(to.minY + (current.minY - from.minY) / from.height * to.height, to.minY), to.maxY - h)
        return CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
    }
}
