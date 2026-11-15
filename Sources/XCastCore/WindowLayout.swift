import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Window positions for the window-management commands.
///
/// All geometry uses a top-left origin coordinate space (y grows downwards),
/// which is what the macOS Accessibility API uses.
public enum WindowPosition: String, CaseIterable, Codable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, almostMaximize, maximizeHeight, center, reasonableSize

    public var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .topLeftQuarter: return "Top Left Quarter"
        case .topRightQuarter: return "Top Right Quarter"
        case .bottomLeftQuarter: return "Bottom Left Quarter"
        case .bottomRightQuarter: return "Bottom Right Quarter"
        case .firstThird: return "First Third"
        case .centerThird: return "Center Third"
        case .lastThird: return "Last Third"
        case .firstTwoThirds: return "First Two Thirds"
        case .lastTwoThirds: return "Last Two Thirds"
        case .maximize: return "Maximize"
        case .almostMaximize: return "Almost Maximize"
        case .maximizeHeight: return "Maximize Height"
        case .center: return "Center"
        case .reasonableSize: return "Reasonable Size"
        }
    }

    /// SF Symbol name used for the command icon.
    public var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeftQuarter: return "rectangle.inset.topleft.filled"
        case .topRightQuarter: return "rectangle.inset.topright.filled"
        case .bottomLeftQuarter: return "rectangle.inset.bottomleft.filled"
        case .bottomRightQuarter: return "rectangle.inset.bottomright.filled"
        case .firstThird, .firstTwoThirds: return "rectangle.leadingthird.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .lastThird, .lastTwoThirds: return "rectangle.trailingthird.inset.filled"
        case .maximize: return "rectangle.inset.filled"
        case .almostMaximize: return "rectangle.center.inset.filled"
        case .maximizeHeight: return "arrow.up.and.down.square"
        case .center: return "rectangle.center.inset.filled"
        case .reasonableSize: return "rectangle.and.arrow.up.right.and.arrow.down.left"
        }
    }

    /// The target frame for a window currently at `current`, on a screen whose
    /// usable area is `visible`.
    public func frame(in visible: CGRect, current: CGRect) -> CGRect {
        let x = visible.minX, y = visible.minY
        let w = visible.width, h = visible.height
        let halfW = (w / 2).rounded(.down), halfH = (h / 2).rounded(.down)
        let thirdW = (w / 3).rounded(.down)

        switch self {
        case .leftHalf: return CGRect(x: x, y: y, width: halfW, height: h)
        case .rightHalf: return CGRect(x: x + w - halfW, y: y, width: halfW, height: h)
        case .topHalf: return CGRect(x: x, y: y, width: w, height: halfH)
        case .bottomHalf: return CGRect(x: x, y: y + h - halfH, width: w, height: halfH)
        case .topLeftQuarter: return CGRect(x: x, y: y, width: halfW, height: halfH)
        case .topRightQuarter: return CGRect(x: x + w - halfW, y: y, width: halfW, height: halfH)
        case .bottomLeftQuarter: return CGRect(x: x, y: y + h - halfH, width: halfW, height: halfH)
        case .bottomRightQuarter: return CGRect(x: x + w - halfW, y: y + h - halfH, width: halfW, height: halfH)
        case .firstThird: return CGRect(x: x, y: y, width: thirdW, height: h)
        case .centerThird: return CGRect(x: x + thirdW, y: y, width: thirdW, height: h)
        case .lastThird: return CGRect(x: x + w - thirdW, y: y, width: thirdW, height: h)
        case .firstTwoThirds: return CGRect(x: x, y: y, width: w - thirdW, height: h)
        case .lastTwoThirds: return CGRect(x: x + thirdW, y: y, width: w - thirdW, height: h)
        case .maximize: return visible
        case .almostMaximize:
            let nw = (w * 0.9).rounded(), nh = (h * 0.9).rounded()
            return CGRect(x: x + ((w - nw) / 2).rounded(), y: y + ((h - nh) / 2).rounded(), width: nw, height: nh)
        case .maximizeHeight:
            return CGRect(x: current.minX, y: y, width: min(current.width, w), height: h)
        case .center:
            let cw = min(current.width, w), ch = min(current.height, h)
            return CGRect(x: x + ((w - cw) / 2).rounded(), y: y + ((h - ch) / 2).rounded(), width: cw, height: ch)
        case .reasonableSize:
            let rw = min(w, max(800, (w * 0.6).rounded())), rh = min(h, max(600, (h * 0.7).rounded()))
            return CGRect(x: x + ((w - rw) / 2).rounded(), y: y + ((h - rh) / 2).rounded(), width: rw, height: rh)
        }
    }

    /// Moves `current` (on `from`) to the equivalent relative position on `to`.
    public static func move(_ current: CGRect, from: CGRect, to: CGRect) -> CGRect {
        guard from.width > 0, from.height > 0 else { return current }
        let rx = (current.minX - from.minX) / from.width
        let ry = (current.minY - from.minY) / from.height
        let width = min(current.width, to.width)
        let height = min(current.height, to.height)
        var x = to.minX + rx * to.width
        var y = to.minY + ry * to.height
        x = min(max(x, to.minX), to.maxX - width)
        y = min(max(y, to.minY), to.maxY - height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }
}
