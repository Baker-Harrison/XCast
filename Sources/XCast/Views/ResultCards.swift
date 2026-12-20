import AppKit
import SwiftUI
import XCastKit

enum ListMetrics {
    static let standardRowHeight: CGFloat = 48
    static let calculationRowHeight: CGFloat = 114
    static let metricRowHeight: CGFloat = 94
    static let headerHeight: CGFloat = 34
    static let verticalPadding: CGFloat = 8

    static func rowHeight(of item: ResultItem, compact: Bool) -> CGFloat {
        guard !compact else { return standardRowHeight }
        return switch item.style {
        case .standard: standardRowHeight
        case .calculation: calculationRowHeight
        case .metric: metricRowHeight
        case .card(_, let h, _): h
        }
    }

    static func frame(of id: String, in sections: [ResultSection], compact: Bool) -> CGRect? {
        var y = verticalPadding
        for s in sections {
            if s.title != nil { y += headerHeight }
            for item in s.items {
                let h = rowHeight(of: item, compact: compact)
                if item.id == id { return CGRect(x: 0, y: y, width: 0, height: h) }
                y += h
            }
        }
        return nil
    }

    static func contentHeight(of sections: [ResultSection], compact: Bool) -> CGFloat {
        sections.reduce(verticalPadding * 2) { acc, s in
            acc + (s.title != nil ? headerHeight : 0) + s.items.reduce(0) { $0 + rowHeight(of: $1, compact: compact) }
        }
    }
}

@MainActor
final class RowScroller {
    fileprivate weak var anchorView: NSView?
    var scrollView: NSScrollView? { anchorView?.enclosingScrollView }

    func reveal(_ frame: CGRect, contentHeight: CGFloat, margin: CGFloat, toTop: Bool, animated: Bool) -> Bool {
        guard let scrollView else { return false }
        let clip = scrollView.contentView, visible = clip.bounds, maxY = max(0, contentHeight - visible.height)
        let target: CGFloat
        if toTop { target = 0 }
        else if frame.minY - margin < visible.minY { target = frame.minY - margin }
        else if frame.maxY + margin > visible.maxY { target = frame.maxY + margin - visible.height }
        else { return true }
        let clamped = min(max(target, 0), maxY)
        guard clamped != visible.minY else { return true }
        let origin = NSPoint(x: visible.minX, y: clamped)
        if animated {
            NSAnimationContext.animate(duration: 0.12) { clip.animator().setBoundsOrigin(origin) } completion: { scrollView.reflectScrolledClipView(clip) }
        } else { clip.scroll(to: origin); scrollView.reflectScrolledClipView(clip) }
        return true
    }
}

struct RowScrollerAnchor: NSViewRepresentable {
    let scroller: RowScroller
    func makeNSView(context: Context) -> NSView { let v = NSView(frame: .zero); scroller.anchorView = v; return v }
    func updateNSView(_ view: NSView, context: Context) { scroller.anchorView = view }
}

struct SelectedDetailPane: View {
    let viewModel: LauncherViewModel
    @ObservedObject private var selection: SelectionState
    init(viewModel: LauncherViewModel) { self.viewModel = viewModel; selection = viewModel.selection }
    var body: some View { DetailPaneView(item: viewModel.selectedItem) }
}

struct SelectableRow<Content: View>: View {
    @ObservedObject private var selection: SelectionState
    let itemID: String
    let content: (Bool) -> Content
    init(selection: SelectionState, itemID: String, @ViewBuilder content: @escaping (Bool) -> Content) {
        self.selection = selection; self.itemID = itemID; self.content = content
    }
    var body: some View { content(selection.id == itemID) }
}

struct ResultListView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @State private var scroller = RowScroller()

    var body: some View {
        let compact = viewModel.currentScreen.showsDetailPane
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk)
                                .lineLimit(1).padding(.bottom, 6).frame(height: ListMetrics.headerHeight, alignment: .bottomLeading).padding(.horizontal, 12)
                        }
                        ForEach(section.items) { item in
                            SelectableRow(selection: viewModel.selection, itemID: item.id) { ResultRow(item: item, isSelected: $0, compact: compact).equatable() }
                                .id(item.id).modifier(ResultItemInteraction(item: item, viewModel: viewModel))
                        }
                    }
                }
                .background(RowScrollerAnchor(scroller: scroller)).padding(.horizontal, 12).padding(.vertical, ListMetrics.verticalPadding)
            }
            .onReceive(viewModel.selection.$id.dropFirst()) { id in
                guard let id, !viewModel.consumeMouseSelection() else { return }
                let isFirst = viewModel.sections.first?.items.first?.id == id
                if let frame = ListMetrics.frame(of: id, in: viewModel.sections, compact: compact),
                   scroller.reveal(frame, contentHeight: ListMetrics.contentHeight(of: viewModel.sections, compact: compact), margin: ListMetrics.verticalPadding, toTop: isFirst, animated: false) { return }
                proxy.scrollTo(id)
            }
        }
    }
}

struct ResultItemInteraction: ViewModifier {
    let item: ResultItem
    let viewModel: LauncherViewModel

    private var canPin: Bool {
        guard viewModel.isAtRoot || viewModel.currentScreen is ToolDirectory else { return false }
        if viewModel.sections.first(where: { $0.id == "direct" })?.items.contains(where: { $0.id == item.id }) == true { return false }
        return ["app:", "cmd:", "tool:", "module:", "script:", "quicklink:"].contains { item.id.hasPrefix($0) }
    }

    func body(content: Content) -> some View {
        let base = content.contentShape(Rectangle())
            .onContinuousHover { if case .active = $0 { viewModel.hover(item) } }
            .onTapGesture { viewModel.click(item) }
            .contextMenu {
                if canPin {
                    let pinned = viewModel.homePins.contains(item.id)
                    Button { viewModel.togglePin(item.id) } label: { Label(pinned ? "Unpin from Tools" : "Pin to Tools", systemImage: pinned ? "pin.slash" : "pin") }
                    Divider()
                }
                if item.filePath != nil {
                    Button { viewModel.select(item); viewModel.togglePreview() } label: { Label("Quick Look", systemImage: "eye") }
                }
                ForEach(item.actions) { action in
                    Button(role: action.isDestructive ? .destructive : nil) { viewModel.select(item); viewModel.perform(action, on: item) } label: {
                        Label(action.title, systemImage: action.symbol)
                    }
                }
            }
        if let path = item.filePath { base.onDrag { FileDrag.provider(path) } } else { base }
    }
}

enum FileDrag {
    static func provider(_ path: String?) -> NSItemProvider {
        guard let path, FileManager.default.fileExists(atPath: path) else { return NSItemProvider() }
        let url = URL(fileURLWithPath: path), p = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        p.suggestedName = url.lastPathComponent; return p
    }
}

extension ResultRow: @MainActor Equatable {
    static func == (lhs: ResultRow, rhs: ResultRow) -> Bool {
        lhs.isSelected == rhs.isSelected && lhs.compact == rhs.compact && lhs.item.id == rhs.item.id
            && lhs.item.title == rhs.item.title && lhs.item.subtitle == rhs.item.subtitle
            && lhs.item.accessory == rhs.item.accessory && lhs.item.icon == rhs.item.icon && lhs.item.style == rhs.item.style
    }
}

struct ResultRow: View {
    let item: ResultItem
    let isSelected: Bool
    var compact = false

    var accessibilityDescription: String { [item.title, item.subtitle, item.accessory].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }

    var body: some View {
        if case .card(_, let height, let build) = item.style, !compact {
            build(isSelected).frame(maxWidth: .infinity).frame(height: height)
        } else {
            content.accessibilityElement(children: .ignore).accessibilityLabel(accessibilityDescription)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch item.style {
        case let .calculation(expr, exprCap, resCap) where !compact:
            HStack(spacing: 0) {
                calcSide(expr, exprCap, .regular, false)
                XCastHairline(.vertical).padding(.vertical, 20)
                calcSide(item.title, resCap, .semibold, true)
            }.frame(maxWidth: .infinity).frame(height: 106).xcastElevated(highlighted: isSelected).padding(.vertical, 4)
        case let .metric(value, caption, symbol, _) where !compact:
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(isSelected ? XCastSurface.invertedFill : XCastSurface.control).frame(width: 38, height: 38)
                    Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(isSelected ? XCastSurface.invertedInk : Color.primary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                    if let sub = item.subtitle { Text(sub).font(.system(size: 12)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(2) }
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(value).font(.system(size: 30, weight: .medium)).tracking(-0.8).monospacedDigit().foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.55)
                    Text(caption).font(.system(size: 11.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk)
                }
            }.padding(.horizontal, 18).frame(maxWidth: .infinity).frame(height: 86).xcastElevated(highlighted: isSelected).padding(.vertical, 4)
        default:
            HStack(spacing: 13) {
                IconView(icon: item.icon, size: 28, isSelected: isSelected)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(item.title).font(.system(size: 14, weight: isSelected ? .semibold : .medium)).foregroundStyle(.primary).lineLimit(1)
                    if let sub = item.subtitle, !sub.isEmpty, !compact {
                        Text(sub).font(.system(size: 12)).foregroundStyle(XCastSurface.secondaryInk).lineLimit(1)
                    }
                }.layoutPriority(1)
                Spacer(minLength: 10)
                if let acc = item.accessory, !acc.isEmpty {
                    Text(acc).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(XCastSurface.secondaryInk).lineLimit(1)
                }
            }
            .padding(.horizontal, 12).frame(height: ListMetrics.standardRowHeight)
            .background {
                if isSelected {
                    let shape = RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                    shape.fill(XCastSurface.selectionFill)
                        .overlay(shape.strokeBorder(XCastSurface.hairline, lineWidth: 0.5))
                }
            }
        }
    }

    private func calcSide(_ text: String, _ caption: String, _ weight: Font.Weight, _ primary: Bool) -> some View {
        VStack(spacing: 6) {
            Text(text).font(.system(size: 32, weight: weight)).tracking(-0.8).monospacedDigit()
                .foregroundStyle(primary ? Color.primary : XCastSurface.secondaryInk).lineLimit(1).minimumScaleFactor(0.45).textSelection(.enabled)
            Text(caption).font(.system(size: 11.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk)
        }.padding(.horizontal, 18).frame(maxWidth: .infinity)
    }
}

struct IconView: View {
    let icon: ItemIcon
    var size: CGFloat = 28
    var isSelected = false

    var body: some View {
        switch icon {
        case .file(let path): Image(nsImage: IconCache.icon(forPath: path)).resizable().interpolation(.high).frame(width: size, height: size)
        case .symbol(let name, _):
            ZStack {
                Circle().fill(isSelected ? XCastSurface.invertedFill : XCastSurface.control)
                Image(systemName: name).font(.system(size: size * 0.48, weight: .medium)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isSelected ? XCastSurface.invertedInk : Color.primary)
            }.frame(width: size + 4, height: size + 4)
        case .text(let text): Text(text).font(.system(size: size * 0.82)).frame(width: size, height: size)
        case .preview(let path): FilePreviewView(path: path, size: size, cornerRadius: size * 0.24).frame(width: size, height: size)
        }
    }
}
