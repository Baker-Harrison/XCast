import AppKit
import Testing
import XCastKit
@testable import XCast

@MainActor
struct EditorScreenTests {
    private func makeEditor(consumingEscape: @escaping () -> Bool = { false }, onClose: @escaping () -> Void = {}) -> HostedEditor {
        HostedEditor(title: "Annotate", preferredSize: CGSize(width: 1100, height: 700), contentView: NSView(),
                     footerHints: [], focus: {}, handleKey: { _ in false },
                     handleEscape: consumingEscape, didClose: onClose)
    }

    @Test func escapeReturnsToThePreviousScreen() {
        let viewModel = LauncherViewModel(environment: .shared)
        let list = ConfirmScreen(title: "Captures", message: "", confirmTitle: "Yes", icon: .text("x")) { _ in }
        viewModel.push(list)
        viewModel.push(EditorScreen(editor: makeEditor(), closesLauncherOnExit: false))

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === list)
        #expect(viewModel.contentSize == LauncherWindowController.size)
    }

    @Test func editorGrowsTheLauncherAndClosingItReleasesTheEditor() {
        var closed = false
        let viewModel = LauncherViewModel(environment: .shared)
        viewModel.push(EditorScreen(editor: makeEditor(onClose: { closed = true }), closesLauncherOnExit: true))
        #expect(viewModel.contentSize == CGSize(width: 1100, height: 700))

        viewModel.popToRoot()

        #expect(closed)
        #expect(viewModel.isAtRoot)
    }

    @Test func escapeConsumedByTheEditorKeepsItOpen() {
        let viewModel = LauncherViewModel(environment: .shared)
        let screen = EditorScreen(editor: makeEditor(consumingEscape: { true }), closesLauncherOnExit: false)
        viewModel.push(screen)

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
    }
}
