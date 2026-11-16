import AppKit
import Testing
import XCastKit
@testable import XCast

@MainActor
struct EditorScreenTests {
    private func makeEditor(escapeResponse: @escaping () -> HostedEditor.EscapeResponse = { .exit }, onSave: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}) -> HostedEditor {
        HostedEditor(title: "Annotate", preferredSize: CGSize(width: 1100, height: 700), contentView: NSView(),
                     footerHints: [], focus: {}, handleKey: { _ in false },
                     handleEscape: escapeResponse, saveChanges: { onSave() }, didClose: onClose)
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
        let screen = EditorScreen(editor: makeEditor(escapeResponse: { .consumed }), closesLauncherOnExit: false)
        viewModel.push(screen)

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
    }

    @Test func unsavedChangesAskInsteadOfLeaving() {
        let viewModel = LauncherViewModel(environment: .shared)
        let editor = makeEditor(escapeResponse: { .confirmDiscard })
        let screen = EditorScreen(editor: editor, closesLauncherOnExit: false)
        viewModel.push(screen)

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
        #expect(editor.isConfirmingDiscard)
    }

    @Test func escapeOnThePromptKeepsEditing() {
        let viewModel = LauncherViewModel(environment: .shared)
        let editor = makeEditor(escapeResponse: { .confirmDiscard })
        let screen = EditorScreen(editor: editor, closesLauncherOnExit: false)
        viewModel.push(screen)
        viewModel.exitEditor()

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
        #expect(!editor.isConfirmingDiscard)
    }

    @Test func discardingLeavesWithoutSaving() {
        var saved = false
        let viewModel = LauncherViewModel(environment: .shared)
        let list = ConfirmScreen(title: "Captures", message: "", confirmTitle: "Yes", icon: .text("x")) { _ in }
        viewModel.push(list)
        viewModel.push(EditorScreen(editor: makeEditor(escapeResponse: { .confirmDiscard }, onSave: { saved = true }),
                                    closesLauncherOnExit: false))
        viewModel.exitEditor()

        viewModel.discardAndExitEditor()

        #expect(viewModel.currentScreen === list)
        #expect(!saved)
    }

    @Test func savingLeavesAfterPersistingChanges() {
        var saved = false
        let viewModel = LauncherViewModel(environment: .shared)
        let list = ConfirmScreen(title: "Captures", message: "", confirmTitle: "Yes", icon: .text("x")) { _ in }
        viewModel.push(list)
        viewModel.push(EditorScreen(editor: makeEditor(escapeResponse: { .confirmDiscard }, onSave: { saved = true }),
                                    closesLauncherOnExit: false))
        viewModel.exitEditor()

        viewModel.saveAndExitEditor()

        #expect(viewModel.currentScreen === list)
        #expect(saved)
    }
}
