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
            FooterKeyHint(label: "Save", keys: "↩", primary: true) { viewModel.saveAndExitEditor() }
            FooterKeyHint(label: "Discard", keys: "⌘⌫", primary: true) { viewModel.discardAndExitEditor() }
            FooterKeyHint(label: "Keep Editing", keys: "Esc", primary: true) { editor.keepEditing() }
        }
    }

    private var standardFooter: some View {
        HStack(spacing: 14) {
            Button { viewModel.exitEditor() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text(viewModel.currentScreen.closesLauncherOnExit ? "Done" : "Back").foregroundStyle(.primary)
                    XCastKeyCap("Esc", compact: true)
                }
                .fixedSize()
            }
            .buttonStyle(.plain)
            Spacer(minLength: 12)
            ForEach(editor.footerHints.indices, id: \.self) { i in
                FooterKeyHint(label: editor.footerHints[i].label, keys: editor.footerHints[i].keys).fixedSize()
            }
        }
    }
}
