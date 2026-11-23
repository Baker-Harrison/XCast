import AppKit
import SwiftUI
import XCastKit

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let editor = viewModel.currentScreen.hostedEditor {
                EditorContainer(editor: editor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                if editor.showsFooter || editor.isConfirmingDiscard {
                    Divider().opacity(0.45)
                    EditorFooterView(viewModel: viewModel, editor: editor)
                }
            } else {
                searchBar
                    .transition(.opacity)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 1)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                LauncherFooterBar(viewModel: viewModel)
            }
        }
        .frame(width: viewModel.contentSize.width, height: viewModel.contentSize.height)
        .overlay(alignment: .bottomTrailing) {
            if viewModel.isActionPanelOpen, let item = viewModel.selectedItem {
                ActionPanelView(item: item, selectedIndex: viewModel.actionPanelIndex,
                                onHover: { viewModel.hoverAction($0) }) { index in
                    viewModel.actionPanelIndex = index
                    viewModel.performActionPanelSelection()
                }
                .padding(.trailing, 10)
                .padding(.bottom, 44)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .overlay {
            if viewModel.isPreviewOpen, let item = viewModel.selectedItem, let path = item.filePath {
                QuickLookOverlay(item: item, path: path) { viewModel.closePreview() }
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.14, extraBounce: 0), value: viewModel.isActionPanelOpen)
        .animation(.easeOut(duration: 0.12), value: viewModel.isPreviewOpen)
        .animation(.easeOut(duration: LauncherWindowController.resizeDuration), value: viewModel.isEditing)
        .animation(.easeOut(duration: 0.12), value: viewModel.currentScreen.hostedEditor?.isConfirmingDiscard)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            if !viewModel.isAtRoot {
                Button {
                    viewModel.pop()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help("Back (Esc)")
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(viewModel.query.isEmpty ? .tertiary : .secondary)
                    .frame(width: 22)
            }

            SearchField(text: $viewModel.query, placeholder: viewModel.currentScreen.searchPlaceholder)
                .frame(height: 26)

            if viewModel.currentScreen.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
            if !viewModel.isAtRoot {
                Text(viewModel.currentScreen.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(Color.primary.opacity(0.07))
                    )
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    @ViewBuilder
    private var content: some View {
        if let text = viewModel.currentScreen.fullText {
            ScrollView {
                Text(text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        } else if viewModel.sections.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No results")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        } else if case .grid(let columns) = viewModel.currentScreen.layout {
            ResultGridView(viewModel: viewModel, columns: columns)
        } else if viewModel.currentScreen.showsDetailPane {
            HStack(spacing: 0) {
                ResultListView(viewModel: viewModel)
                    .frame(width: 292)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 1)
                SelectedDetailPane(viewModel: viewModel)
            }
        } else {
            ResultListView(viewModel: viewModel)
        }
    }
}

struct LauncherFooterBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject private var selection: SelectionState

    init(viewModel: LauncherViewModel) {
        self.viewModel = viewModel
        selection = viewModel.selection
    }

    var body: some View {
        let _ = selection.id
        let item = viewModel.selectedItem
        let primaryAction = item?.actions.first
        let hasActions = (item?.actions.count ?? 0) > 1

        if viewModel.toast != nil || primaryAction != nil {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.primary.opacity(0.05))
                    .frame(height: 1)
                HStack(spacing: 10) {
                    if let toast = viewModel.toast {
                        ToastInlineView(toast: toast)
                            .transition(.opacity)
                    } else if let item {
                        HStack(spacing: 6) {
                            IconView(icon: item.icon, size: 15)
                            Text(item.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 16)

                    if let primaryAction, let item {
                        Button {
                            viewModel.perform(primaryAction, on: item)
                        } label: {
                            HStack(spacing: 6) {
                                Text(primaryAction.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary.opacity(0.85))
                                KeyCap(text: "↵")
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if hasActions {
                        Rectangle()
                            .fill(Color.primary.opacity(0.1))
                            .frame(width: 1, height: 12)
                        Button {
                            viewModel.toggleActionPanel()
                        } label: {
                            HStack(spacing: 6) {
                                Text("Actions")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                KeyCap(text: "⌘K")
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 36)
            }
            .animation(.easeOut(duration: 0.14), value: viewModel.toast != nil)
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

    private var compact: Bool { viewModel.currentScreen.showsDetailPane }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .padding(.bottom, 3)
                                .frame(height: ListMetrics.headerHeight, alignment: .bottomLeading)
                                .padding(.horizontal, 10)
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
                .padding(.horizontal, 8)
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
