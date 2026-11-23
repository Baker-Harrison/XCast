import AppKit
import SwiftUI
import XCastKit

struct EditorContainer: NSViewRepresentable {
    let editor: HostedEditor

    func makeNSView(context: Context) -> NSView { editor.contentView }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct EditorFooterView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var editor: HostedEditor

    var body: some View {
        Group {
            if editor.isConfirmingDiscard {
                discardPrompt
            } else {
                standardFooter
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .frame(height: 36)
    }

    private var discardPrompt: some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
            Text("Unsaved changes")
            Spacer()
            promptButton("Save", keys: "↩") { viewModel.saveAndExitEditor() }
            promptButton("Discard", keys: "⌘⌫") { viewModel.discardAndExitEditor() }
            promptButton("Keep Editing", keys: "Esc") { editor.keepEditing() }
        }
    }

    private func promptButton(_ title: String, keys: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).foregroundStyle(.primary)
                KeyCap(text: keys)
            }
        }
        .buttonStyle(.plain)
    }

    private var standardFooter: some View {
        HStack(spacing: 14) {
            Button { viewModel.exitEditor() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text(viewModel.currentScreen.closesLauncherOnExit ? "Done" : "Back").foregroundStyle(.primary)
                    KeyCap(text: "Esc")
                }
                .fixedSize()
            }
            .buttonStyle(.plain)
            Spacer(minLength: 12)
            ForEach(editor.footerHints.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    Text(editor.footerHints[index].label).foregroundStyle(.secondary)
                    KeyCap(text: editor.footerHints[index].keys)
                }
                .fixedSize()
            }
        }
    }
}
