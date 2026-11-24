import AppKit
import SwiftUI
import XCastKit

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            if let editor = viewModel.currentScreen.hostedEditor {
                EditorContainer(editor: editor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                if editor.showsFooter || editor.isConfirmingDiscard {
                    XCastHairline()
                    EditorFooterView(viewModel: viewModel, editor: editor)
                }
            } else if let workspace = viewModel.currentScreen.moduleWorkspace,
                      let workspaceView = viewModel.currentScreen.workspaceView {
                workspaceHeader(workspace)
                XCastHairline()
                workspaceView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                WorkspaceFooterBar(viewModel: viewModel, workspace: workspace)
            } else {
                searchBar
                    .transition(.opacity)
                XCastHairline()
                if viewModel.isAtRoot && viewModel.query.isEmpty {
                    LauncherHomeHeader(viewModel: viewModel)
                    XCastHairline()
                }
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
                .padding(.trailing, 12)
                .padding(.bottom, 46)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .overlay {
            if viewModel.isPreviewOpen, let item = viewModel.selectedItem, let path = item.filePath {
                QuickLookOverlay(item: item, path: path) { viewModel.closePreview() }
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.16, extraBounce: 0), value: viewModel.isActionPanelOpen)
        .animation(.easeOut(duration: 0.12), value: viewModel.isPreviewOpen)
        .animation(.easeOut(duration: LauncherWindowController.resizeDuration), value: viewModel.isEditing)
        .animation(.easeOut(duration: 0.12), value: viewModel.currentScreen.hostedEditor?.isConfirmingDiscard)
    }

    private func workspaceHeader(_ workspace: ModuleWorkspace) -> some View {
        HStack(spacing: 12) {
            HeaderIconButton(symbol: "chevron.left", help: "Back (Esc)") {
                viewModel.pop()
            }
            Image(systemName: workspace.symbol)
                .font(.system(size: 15, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(workspace.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle = workspace.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if let moduleID = viewModel.currentScreen.moduleID {
                HeaderIconButton(symbol: "gearshape", help: "\(workspace.title) Settings (⌘,)") {
                    viewModel.openSettings(.module(moduleID))
                }
            }
        }
        .padding(.horizontal, 18)
        .frame(height: XCastMetrics.headerHeight)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            if !viewModel.isAtRoot {
                HeaderIconButton(symbol: "chevron.left", help: "Back (Esc)") {
                    viewModel.pop()
                }
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(viewModel.query.isEmpty ? .tertiary : .primary)
                    .frame(width: 22)
            }

            SearchField(text: $viewModel.query, placeholder: viewModel.currentScreen.searchPlaceholder)
                .frame(height: 28)

            if viewModel.currentScreen.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
            if !viewModel.isAtRoot {
                Text(viewModel.currentScreen.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(XCastSurface.hoverFill(for: colorScheme))
                    )
            }
        }
        .padding(.horizontal, 18)
        .frame(height: XCastMetrics.headerHeight)
    }

    @ViewBuilder
    private var content: some View {
        if let text = viewModel.currentScreen.fullText {
            ScrollView {
                Text(text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            }
        } else if viewModel.sections.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.quaternary)
                Text("No results")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        } else if case .grid(let columns) = viewModel.currentScreen.layout {
            ResultGridView(viewModel: viewModel, columns: columns)
        } else if viewModel.currentScreen.showsDetailPane {
            HStack(spacing: 0) {
                ResultListView(viewModel: viewModel)
                    .frame(width: 286)
                XCastHairline(.vertical)
                SelectedDetailPane(viewModel: viewModel)
            }
        } else {
            ResultListView(viewModel: viewModel)
        }
    }
}

private struct HeaderIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(hovering ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.hoverFill(for: colorScheme))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
