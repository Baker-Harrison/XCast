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
    let editor: HostedEditor

    var body: some View {
        HStack(spacing: 14) {
            Button { viewModel.exitEditor() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text(viewModel.currentScreen.closesLauncherOnExit ? "Done" : "Back").foregroundStyle(.primary)
                    KeyCap(text: "Esc")
                }
            }
            .buttonStyle(.plain)
            Spacer()
            ForEach(editor.footerHints.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    Text(editor.footerHints[index].label).foregroundStyle(.secondary)
                    KeyCap(text: editor.footerHints[index].keys)
                }
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .frame(height: 36)
    }
}
