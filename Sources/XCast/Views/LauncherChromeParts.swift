import AppKit
import SwiftUI
import XCastKit

struct WorkspaceFooterBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    let workspace: ModuleWorkspace
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            XCastHairline()
            HStack(spacing: 14) {
                if let toast = viewModel.toast {
                    ToastInlineView(toast: toast)
                        .transition(.opacity)
                } else {
                    HStack(spacing: 6) {
                        Text("XCast")
                            .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                        Text(workspace.title)
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    }
                    .font(.system(size: 12, weight: .medium))
                }
                Spacer(minLength: 12)
                ForEach(workspace.footerHints.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        Text(workspace.footerHints[index].label)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                        KeyCap(text: workspace.footerHints[index].keys)
                    }
                }
                Button { viewModel.pop() } label: {
                    HStack(spacing: 6) {
                        Text("Home")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        KeyCap(text: "Esc")
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .frame(height: XCastMetrics.footerHeight)
        }
    }
}

struct LauncherFooterBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject private var selection: SelectionState
    @Environment(\.colorScheme) private var colorScheme

    init(viewModel: LauncherViewModel) {
        self.viewModel = viewModel
        selection = viewModel.selection
    }

    var body: some View {
        let _ = selection.id
        let item = viewModel.selectedItem
        let primaryAction = item?.actions.first
        let hasActions = (item?.actions.count ?? 0) > 1
        let hasPreview = item?.filePath != nil

        VStack(spacing: 0) {
            XCastHairline()
            HStack(spacing: 12) {
                if let toast = viewModel.toast {
                    ToastInlineView(toast: toast)
                        .transition(.opacity)
                } else {
                    breadcrumb
                }

                Spacer(minLength: 16)

                if hasPreview {
                    Button {
                        viewModel.togglePreview()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Preview")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            KeyCap(text: "Space")
                        }
                    }
                    .buttonStyle(.plain)
                }

                if hasActions {
                    Button {
                        viewModel.toggleActionPanel()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Actions")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            KeyCap(text: "⌘K")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if let primaryAction, let item {
                    Button {
                        viewModel.perform(primaryAction, on: item)
                    } label: {
                        HStack(spacing: 6) {
                            Text(primaryAction.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                            XCastKeyCap("↵", compact: true, inverted: true)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(XCastSurface.invertedFill(for: colorScheme))
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: XCastMetrics.footerHeight)
        }
        .animation(.easeOut(duration: 0.14), value: viewModel.toast != nil)
    }

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            if viewModel.isAtRoot {
                Text("XCast")
                    .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                if !viewModel.query.isEmpty {
                    Text("·")
                        .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                    Text("\(viewModel.items.count) result\(viewModel.items.count == 1 ? "" : "s")")
                        .monospacedDigit()
                        .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                }
            } else {
                Text("XCast")
                    .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                Text(viewModel.currentScreen.title)
                    .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                if !viewModel.items.isEmpty {
                    Text("·")
                        .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                    Text("\(viewModel.items.count)")
                        .monospacedDigit()
                        .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                }
            }
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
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
                            .contentShape(Rectangle())
                            .onDrag { FileDrag.provider(item.filePath) }
                            .onContinuousHover { phase in
                                if case .active = phase { viewModel.hover(item) }
                            }
                            .onTapGesture { viewModel.click(item) }
                            .contextMenu {
                                ForEach(Array(item.actions.enumerated()), id: \.element.id) { _, action in
                                    Button(role: action.isDestructive ? .destructive : nil) {
                                        viewModel.select(item)
                                        viewModel.perform(action, on: item)
                                    } label: {
                                        Label(action.title, systemImage: action.symbol)
                                    }
                                }
                            }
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

enum FileDrag {
    static func provider(_ path: String?) -> NSItemProvider {
        guard let path, FileManager.default.fileExists(atPath: path) else { return NSItemProvider() }
        let url = URL(fileURLWithPath: path)
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        provider.suggestedName = url.lastPathComponent
        return provider
    }
}

struct KeyCap: View {
    let text: String

    var body: some View {
        XCastKeyCap(text, compact: true)
    }
}
