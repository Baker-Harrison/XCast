import AppKit
import SwiftUI
import XCastKit

struct LauncherBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shade = colorScheme == .dark ? 0.06 : 0.97
        return Color(red: shade, green: shade, blue: shade + 0.01)
            .opacity(reduceTransparency ? 1 : 0.92)
    }
}

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                if workspace.id != "media" {
                    workspaceHeader(workspace)
                    XCastHairline()
                }
                workspaceView
                    .overlay(alignment: .topLeading) {
                        if workspace.id == "media" {
                            Button { viewModel.pop() } label: {
                                Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white).frame(width: 32, height: 32)
                                    .background(.black.opacity(0.5), in: Circle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("Back").padding(14)
                        }
                    }
                    .environment(\.finishWorkspace, FinishWorkspace { viewModel.close() })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                searchBar
                    .transition(.opacity)
                if !viewModel.idleSearch {
                    XCastHairline()
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: viewModel.isEditing ? nil : viewModel.contentSize.width,
               height: viewModel.isEditing ? nil : viewModel.contentSize.height)
        .overlay(alignment: .bottom) {
            if let toast = viewModel.toast, !viewModel.isEditing {
                ToastInlineView(toast: toast)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(XCastSurface.elevated(for: colorScheme)))
                    .overlay(Capsule().strokeBorder(XCastSurface.hairline(for: colorScheme)))
                    .padding(14)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: viewModel.toast != nil)
        .overlay(alignment: .bottomTrailing) {
            if viewModel.isActionPanelOpen, let item = viewModel.selectedItem {
                ActionPanelView(item: item, selectedIndex: viewModel.actionPanelIndex,
                                onHover: { viewModel.hoverAction($0) }) { index in
                    viewModel.actionPanelIndex = index
                    viewModel.performActionPanelSelection()
                }
                .padding(.trailing, 14)
                .padding(.bottom, 14)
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
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    private func workspaceHeader(_ workspace: ModuleWorkspace) -> some View {
        HStack(spacing: 14) {
            HeaderCircleButton(symbol: "chevron.left", help: "Back") { viewModel.pop() }
            Text(workspace.title).font(.system(size: 16, weight: .semibold)).tracking(-0.25).lineLimit(1)
            Spacer(minLength: 12)
            if let moduleID = viewModel.currentScreen.moduleID {
                HeaderCircleButton(symbol: "gearshape", help: "\(workspace.title) Settings") { viewModel.openSettings(.module(moduleID)) }
            }
        }
        .padding(.horizontal, 18)
        .frame(height: XCastMetrics.headerHeight)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            if !viewModel.isAtRoot {
                HeaderCircleButton(symbol: "chevron.left", help: "Back") { viewModel.pop() }
            }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(viewModel.query.isEmpty ? XCastSurface.secondaryInk(for: colorScheme) : Color.primary)
                    .frame(width: 20)
                SearchField(text: $viewModel.query, placeholder: viewModel.currentScreen.searchPlaceholder)
                    .frame(height: 26)
                if viewModel.currentScreen.isLoading { ProgressView().controlSize(.small) }
                if !viewModel.query.isEmpty {
                    Button { viewModel.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    }
                    .buttonStyle(.plain).help("Clear")
                }
                if viewModel.idleSearch {
                    ActivityMenu(viewModel: viewModel)
                } else if !viewModel.isAtRoot {
                    Text(viewModel.currentScreen.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(XCastSurface.control(for: colorScheme)))
                }
            }
            .padding(.horizontal, 5).frame(height: 44)
        }
        .padding(.horizontal, 16).frame(height: XCastMetrics.headerHeight)
    }

    @ViewBuilder
    private var content: some View {
        if let text = viewModel.currentScreen.fullText {
            ScrollView {
                Text(text).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
        } else if viewModel.sections.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 24, weight: .light)).foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                Text("No results").font(.system(size: 14, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
            }
        } else if case .grid(let columns) = viewModel.currentScreen.layout {
            ResultGridView(viewModel: viewModel, columns: columns)
        } else if viewModel.currentScreen.showsDetailPane {
            HStack(spacing: 0) {
                ResultListView(viewModel: viewModel).frame(width: 324)
                XCastHairline(.vertical)
                SelectedDetailPane(viewModel: viewModel)
            }
        } else {
            ResultListView(viewModel: viewModel)
        }
    }
}

private struct HeaderCircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hovering ? XCastSurface.invertedInk(for: colorScheme) : Color.primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(hovering ? XCastSurface.invertedFill(for: colorScheme) : XCastSurface.control(for: colorScheme)))
                .contentShape(Circle())
                .scaleEffect(hovering ? 1.04 : 1.0)
        }
        .buttonStyle(.plain).help(help).onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
    }
}
