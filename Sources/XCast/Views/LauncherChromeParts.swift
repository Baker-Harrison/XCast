import AppKit
import SwiftUI
import XCastKit

struct FooterKeyHint: View {
    let label: String
    let keys: String
    var primary = false
    var action: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let content = HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: primary ? .semibold : .medium))
                .foregroundStyle(primary ? Color.primary : XCastSurface.secondaryInk(for: colorScheme))
            XCastKeyCap(keys, compact: true)
        }
        .contentShape(Rectangle())
        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

struct SelectedDetailPane: View {
    let viewModel: LauncherViewModel
    @ObservedObject private var selection: SelectionState

    init(viewModel: LauncherViewModel) {
        self.viewModel = viewModel
        selection = viewModel.selection
    }

    var body: some View {
        DetailPaneView(item: viewModel.selectedItem)
    }
}

struct SelectableRow<Content: View>: View {
    @ObservedObject private var selection: SelectionState
    let itemID: String
    let content: (Bool) -> Content

    init(selection: SelectionState, itemID: String, @ViewBuilder content: @escaping (Bool) -> Content) {
        self.selection = selection
        self.itemID = itemID
        self.content = content
    }

    var body: some View {
        content(selection.id == itemID)
    }
}

struct ResultListView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @State private var scroller = RowScroller()
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { viewModel.currentScreen.showsDetailPane }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            Text(title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                                .lineLimit(1)
                                .padding(.bottom, 6)
                                .frame(height: ListMetrics.headerHeight, alignment: .bottomLeading)
                                .padding(.horizontal, 12)
                        }
                        ForEach(section.items) { item in
                            SelectableRow(selection: viewModel.selection, itemID: item.id) { isSelected in
                                ResultRow(item: item, isSelected: isSelected, compact: compact).equatable()
                            }
                            .id(item.id)
                            .modifier(ResultItemInteraction(item: item, viewModel: viewModel))
                        }
                    }
                }
                .background(RowScrollerAnchor(scroller: scroller))
                .padding(.horizontal, 12)
                .padding(.vertical, ListMetrics.verticalPadding)
            }
            .onReceive(viewModel.selection.$id.dropFirst()) { id in
                guard let id, !viewModel.consumeMouseSelection() else { return }
                let isFirst = viewModel.sections.first?.items.first?.id == id
                let frame = ListMetrics.frame(of: id, in: viewModel.sections, compact: viewModel.currentScreen.showsDetailPane)
                if let frame, scroller.reveal(frame, contentHeight: ListMetrics.contentHeight(of: viewModel.sections, compact: viewModel.currentScreen.showsDetailPane), margin: ListMetrics.verticalPadding, toTop: isFirst, animated: false) { return }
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
        let base = content
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active = phase { viewModel.hover(item) }
            }
            .onTapGesture { viewModel.click(item) }
            .contextMenu {
                if canPin {
                    let pinned = viewModel.homePins.contains(item.id)
                    Button { viewModel.togglePin(item.id) } label: {
                        Label(pinned ? "Unpin from Tools" : "Pin to Tools", systemImage: pinned ? "pin.slash" : "pin")
                    }
                    Divider()
                }
                if item.filePath != nil {
                    Button {
                        viewModel.select(item)
                        viewModel.togglePreview()
                    } label: {
                        Label("Quick Look", systemImage: "eye")
                    }
                }
                ForEach(item.actions) { action in
                    Button(role: action.isDestructive ? .destructive : nil) {
                        viewModel.select(item)
                        viewModel.perform(action, on: item)
                    } label: {
                        Label(action.title, systemImage: action.symbol)
                    }
                }
            }
        if let path = item.filePath {
            base.onDrag { FileDrag.provider(path) }
        } else {
            base
        }
    }
}

enum FileDrag {
    static func provider(_ path: String?) -> NSItemProvider {
        guard let path, FileManager.default.fileExists(atPath: path) else { return NSItemProvider() }
        let url = URL(fileURLWithPath: path)
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        provider.suggestedName = url.lastPathComponent
        return provider
    }
}
