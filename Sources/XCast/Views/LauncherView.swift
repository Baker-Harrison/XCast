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
            } else if let workspace = viewModel.currentScreen.moduleWorkspace,
                      let workspaceView = viewModel.currentScreen.workspaceView {
                workspaceHeader(workspace)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 1)
                workspaceView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                WorkspaceFooterBar(viewModel: viewModel, workspace: workspace)
            } else {
                searchBar
                    .transition(.opacity)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 1)
                if viewModel.isAtRoot && viewModel.query.isEmpty {
                    LauncherHomeHeader(viewModel: viewModel)
                    Rectangle()
                        .fill(Color.primary.opacity(0.06))
                        .frame(height: 1)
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
                .padding(.trailing, 10)
                .padding(.bottom, 42)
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

    private func workspaceHeader(_ workspace: ModuleWorkspace) -> some View {
        HStack(spacing: 10) {
            backButton
            XCastIconBadge(symbol: workspace.symbol, color: workspace.tint, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(workspace.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle = workspace.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if let moduleID = viewModel.currentScreen.moduleID {
                Button {
                    viewModel.openSettings(.module(moduleID))
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("\(workspace.title) Settings (⌘,)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: XCastMetrics.headerHeight)
    }

    private var backButton: some View {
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
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            if !viewModel.isAtRoot {
                backButton
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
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
                    .frame(width: 286)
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
