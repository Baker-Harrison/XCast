import AppKit
import SwiftUI
import XCastKit

struct LauncherBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shade = colorScheme == .dark ? 0.06 : 0.97
        Color(red: shade, green: shade, blue: shade + 0.01).opacity(reduceTransparency ? 1 : 0.92)
    }
}

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let editor = viewModel.currentScreen.hostedEditor {
                EditorContainer(editor: editor).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
                if editor.showsFooter || editor.isConfirmingDiscard {
                    XCastHairline()
                    EditorFooterView(viewModel: viewModel, editor: editor)
                }
            } else if let ws = viewModel.currentScreen.moduleWorkspace, let wsView = viewModel.currentScreen.workspaceView {
                if ws.id != "media" {
                    HStack(spacing: 14) {
                        HeaderCircleButton(symbol: "chevron.left", help: "Back") { viewModel.pop() }
                        Text(ws.title).font(.system(size: 16, weight: .semibold)).tracking(-0.25).lineLimit(1)
                        Spacer(minLength: 12)
                        if let moduleID = viewModel.currentScreen.moduleID {
                            HeaderCircleButton(symbol: "gearshape", help: "\(ws.title) Settings") { viewModel.openSettings(.module(moduleID)) }
                        }
                    }
                    .padding(.horizontal, 18).frame(height: XCastMetrics.headerHeight)
                    XCastHairline()
                }
                wsView.environment(\.finishWorkspace, FinishWorkspace { viewModel.close() }).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                searchBar.transition(.opacity)
                if !viewModel.idleSearch {
                    content.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
                }
            }
        }
        .frame(width: viewModel.isEditing ? nil : viewModel.contentSize.width, height: viewModel.isEditing ? nil : viewModel.contentSize.height)
        .overlay(alignment: .bottom) {
            if let toast = viewModel.toast, !viewModel.isEditing {
                ToastInlineView(toast: toast).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(XCastSurface.elevated)).overlay(Capsule().strokeBorder(XCastSurface.hairline))
                    .padding(14).allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: viewModel.toast != nil)
        .overlay(alignment: .bottomTrailing) {
            if viewModel.isActionPanelOpen, let item = viewModel.selectedItem {
                ActionPanelView(item: item, selectedIndex: viewModel.actionPanelIndex, onHover: { viewModel.hoverAction($0) }) { idx in
                    viewModel.actionPanelIndex = idx; viewModel.performActionPanelSelection()
                }
                .padding([.trailing, .bottom], 14).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .overlay {
            if viewModel.isPreviewOpen, let item = viewModel.selectedItem, let path = item.filePath {
                QuickLookOverlay(item: item, path: path) { viewModel.closePreview() }.transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.16, extraBounce: 0), value: viewModel.isActionPanelOpen)
        .animation(.easeOut(duration: 0.12), value: viewModel.isPreviewOpen)
        .animation(.easeOut(duration: LauncherWindowController.resizeDuration), value: viewModel.isEditing)
        .animation(.easeOut(duration: 0.12), value: viewModel.currentScreen.hostedEditor?.isConfirmingDiscard)
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            if !viewModel.isAtRoot { HeaderCircleButton(symbol: "chevron.left", help: "Back") { viewModel.pop() } }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(viewModel.query.isEmpty ? XCastSurface.secondaryInk : Color.primary).frame(width: 20)
                SearchField(text: $viewModel.query, placeholder: viewModel.currentScreen.searchPlaceholder).frame(height: 26)
                if viewModel.currentScreen.isLoading { ProgressView().controlSize(.small) }
                if !viewModel.query.isEmpty {
                    Button { viewModel.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(XCastSurface.secondaryInk) }
                        .buttonStyle(.plain).help("Clear")
                }
                if !viewModel.isAtRoot {
                    Text(viewModel.currentScreen.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(XCastSurface.secondaryInk)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(XCastSurface.control))
                }
            }
            .padding(.horizontal, 5).frame(height: 44)
        }
        .padding(.horizontal, 16).frame(height: XCastMetrics.headerHeight)
    }

    @ViewBuilder
    private var content: some View {
        if let text = viewModel.currentScreen.fullText {
            ScrollView { Text(text).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(18) }
        } else if viewModel.sections.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 24, weight: .light)).foregroundStyle(XCastSurface.mutedInk)
                Text("No results").font(.system(size: 14, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk)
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
    let symbol, help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hovering ? XCastSurface.invertedInk : Color.primary).frame(width: 34, height: 34)
                .background(Circle().fill(hovering ? XCastSurface.invertedFill : XCastSurface.control))
                .contentShape(Circle()).scaleEffect(hovering ? 1.04 : 1.0)
        }
        .buttonStyle(.plain).help(help).onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
    }
}

final class SearchTextField: NSTextField {}

struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String

    func makeNSView(context: Context) -> SearchTextField {
        let f = SearchTextField()
        f.isBordered = false; f.isBezeled = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 19, weight: .medium); f.textColor = .labelColor
        f.isEditable = true; f.isSelectable = true; f.usesSingleLineMode = true; f.lineBreakMode = .byTruncatingTail
        f.cell?.wraps = false; f.cell?.isScrollable = true; f.delegate = context.coordinator
        f.placeholderAttributedString = attrPlaceholder; f.stringValue = text
        return f
    }

    func updateNSView(_ f: SearchTextField, context: Context) {
        context.coordinator.text = $text
        if f.stringValue != text { f.stringValue = text }
        if f.placeholderAttributedString?.string != placeholder { f.placeholderAttributedString = attrPlaceholder }
    }

    private var attrPlaceholder: NSAttributedString {
        NSAttributedString(string: placeholder, attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 19, weight: .regular)])
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ note: Notification) {
            if let f = note.object as? NSTextField, text.wrappedValue != f.stringValue { text.wrappedValue = f.stringValue }
        }
    }
}

struct EditorContainer: NSViewRepresentable {
    let editor: HostedEditor
    func makeNSView(context: Context) -> NSView { editor.contentView }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct EditorFooterView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var editor: HostedEditor

    var body: some View {
        HStack(spacing: 14) {
            if editor.isConfirmingDiscard {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text("Unsaved changes")
                Spacer()
                FooterKeyHint(label: "Save", keys: "↩", primary: true) { viewModel.saveAndExitEditor() }
                FooterKeyHint(label: "Discard", keys: "⌘⌫", primary: true) { viewModel.discardAndExitEditor() }
                FooterKeyHint(label: "Keep Editing", keys: "Esc", primary: true) { editor.keepEditing() }
            } else {
                Button { viewModel.exitEditor() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                        Text(viewModel.currentScreen.closesLauncherOnExit ? "Done" : "Back").foregroundStyle(.primary)
                        XCastKeyCap("Esc", compact: true)
                    }.fixedSize()
                }.buttonStyle(.plain)
                Spacer(minLength: 12)
                ForEach(editor.footerHints.indices, id: \.self) { i in
                    FooterKeyHint(label: editor.footerHints[i].label, keys: editor.footerHints[i].keys).fixedSize()
                }
            }
        }
        .font(.system(size: 12)).padding(.horizontal, 14).frame(height: 36)
    }
}

struct FooterKeyHint: View {
    let label, keys: String
    var primary = false
    var action: (() -> Void)? = nil

    var body: some View {
        let content = HStack(spacing: 6) {
            Text(label).font(.system(size: 11.5, weight: primary ? .semibold : .medium)).foregroundStyle(primary ? Color.primary : XCastSurface.secondaryInk)
            XCastKeyCap(keys, compact: true)
        }.contentShape(Rectangle())
        if let action { Button(action: action) { content }.buttonStyle(.plain) } else { content }
    }
}
