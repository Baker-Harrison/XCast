import AppKit
import SwiftUI

enum ListMetrics {
    static let standardRowHeight: CGFloat = 48
    static let calculationRowHeight: CGFloat = 114
    static let metricRowHeight: CGFloat = 94
    static let headerHeight: CGFloat = 34
    static let verticalPadding: CGFloat = 8

    static func rowHeight(of item: ResultItem, compact: Bool) -> CGFloat {
        guard !compact else { return standardRowHeight }
        switch item.style {
        case .standard: return standardRowHeight
        case .calculation: return calculationRowHeight
        case .metric: return metricRowHeight
        case .card(_, let height, _): return height
        }
    }

    static func frame(of id: String, in sections: [ResultSection], compact: Bool) -> CGRect? {
        var y = verticalPadding
        for section in sections {
            if section.title != nil { y += headerHeight }
            for item in section.items {
                let height = rowHeight(of: item, compact: compact)
                if item.id == id { return CGRect(x: 0, y: y, width: 0, height: height) }
                y += height
            }
        }
        return nil
    }

    static func contentHeight(of sections: [ResultSection], compact: Bool) -> CGFloat {
        var y = verticalPadding * 2
        for section in sections {
            if section.title != nil { y += headerHeight }
            for item in section.items { y += rowHeight(of: item, compact: compact) }
        }
        return y
    }
}

enum GridMetrics {
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 12
    static let spacing: CGFloat = 10
    static let headerHeight: CGFloat = 20
    static let tilePadding: CGFloat = 5
    static let previewAspectRatio: CGFloat = 16.0 / 10.0
    static let captionSpacing: CGFloat = 7
    static let captionHeight: CGFloat = 32

    static func tileHeight(width: CGFloat, columns: Int) -> CGFloat {
        let inner = width - horizontalPadding * 2
        let tileWidth = (inner - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let previewWidth = tileWidth - tilePadding * 2
        return tilePadding * 2 + previewWidth / previewAspectRatio + captionSpacing + captionHeight
    }

    static func frame(of id: String, in sections: [ResultSection], columns: Int, width: CGFloat) -> CGRect? {
        let tileHeight = tileHeight(width: width, columns: columns)
        var y = verticalPadding
        for section in sections {
            if section.title != nil { y += headerHeight + spacing }
            for start in stride(from: 0, to: section.items.count, by: columns) {
                let row = section.items[start..<min(start + columns, section.items.count)]
                if row.contains(where: { $0.id == id }) { return CGRect(x: 0, y: y, width: 0, height: tileHeight) }
                y += tileHeight + spacing
            }
        }
        return nil
    }

    static func contentHeight(of sections: [ResultSection], columns: Int, width: CGFloat) -> CGFloat {
        let tileHeight = tileHeight(width: width, columns: columns)
        var y = verticalPadding * 2
        var entries = 0
        for section in sections {
            if section.title != nil { y += headerHeight; entries += 1 }
            let rows = (section.items.count + columns - 1) / columns
            y += CGFloat(rows) * tileHeight
            entries += rows
        }
        return y + spacing * CGFloat(max(0, entries - 1))
    }
}

@MainActor
final class RowScroller {
    fileprivate weak var anchorView: NSView?

    var scrollView: NSScrollView? { anchorView?.enclosingScrollView }

    func reveal(_ frame: CGRect, contentHeight: CGFloat, margin: CGFloat, toTop: Bool, animated: Bool) -> Bool {
        guard let scrollView else { return false }
        let clip = scrollView.contentView
        let visible = clip.bounds
        let maxY = max(0, contentHeight - visible.height)
        let target: CGFloat
        if toTop {
            target = 0
        } else if frame.minY - margin < visible.minY {
            target = frame.minY - margin
        } else if frame.maxY + margin > visible.maxY {
            target = frame.maxY + margin - visible.height
        } else {
            return true
        }
        let clamped = min(max(target, 0), maxY)
        guard clamped != visible.minY else { return true }
        let origin = NSPoint(x: visible.minX, y: clamped)
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                clip.animator().setBoundsOrigin(origin)
            } completionHandler: {
                Task { @MainActor in scrollView.reflectScrolledClipView(clip) }
            }
        } else {
            clip.scroll(to: origin)
            scrollView.reflectScrolledClipView(clip)
        }
        return true
    }
}

struct RowScrollerAnchor: NSViewRepresentable {
    let scroller: RowScroller

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        scroller.anchorView = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        scroller.anchorView = view
    }
}
