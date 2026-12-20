import AppKit
import Testing
import XCastKit
@testable import XCast

@MainActor
struct EditorScreenTests {
    private func makeViewModel() -> LauncherViewModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-editor-\(UUID().uuidString)", isDirectory: true)
        let env = AppEnvironment(host: DetachedHost(), preferences: .isolated(named: "editor-\(UUID().uuidString)"),
                                 supportDirectory: dir, modules: [])
        return LauncherViewModel(environment: env)
    }

    private func makeEditor(escapeResponse: @escaping () -> HostedEditor.EscapeResponse = { .exit }, onSave: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}) -> HostedEditor {
        HostedEditor(title: "Annotate", preferredSize: CGSize(width: 1100, height: 700), contentView: NSView(),
                     footerHints: [], focus: {}, handleKey: { _ in false },
                     handleEscape: escapeResponse, saveChanges: { onSave() }, didClose: onClose)
    }

    @Test func escapeReturnsToThePreviousScreen() {
        let viewModel = makeViewModel()
        let list = ConfirmScreen(title: "Captures", message: "", confirmTitle: "Yes", icon: .text("x")) { _ in }
        viewModel.push(list)
        viewModel.push(EditorScreen(editor: makeEditor(), closesLauncherOnExit: false))

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === list)
        #expect(viewModel.contentSize == LauncherWindowController.size)
    }

    @Test func editorGrowsTheLauncherAndClosingItReleasesTheEditor() {
        var closed = false
        let viewModel = makeViewModel()
        viewModel.push(EditorScreen(editor: makeEditor(onClose: { closed = true }), closesLauncherOnExit: true))
        #expect(viewModel.contentSize == CGSize(width: 1100, height: 700))

        viewModel.popToRoot()

        #expect(closed)
        #expect(viewModel.isAtRoot)
    }

    @Test func escapeConsumedByTheEditorKeepsItOpen() {
        let viewModel = makeViewModel()
        let screen = EditorScreen(editor: makeEditor(escapeResponse: { .consumed }), closesLauncherOnExit: false)
        viewModel.push(screen)

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
    }

    @Test func unsavedChangesAskInsteadOfLeaving() {
        let viewModel = makeViewModel()
        let editor = makeEditor(escapeResponse: { .confirmDiscard })
        let screen = EditorScreen(editor: editor, closesLauncherOnExit: false)
        viewModel.push(screen)

        viewModel.exitEditor()

        #expect(viewModel.currentScreen === screen)
        #expect(editor.isConfirmingDiscard)
    }

    @Test func escapeOnThePromptKeepsEditing() {
        let viewModel = makeViewModel()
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
        let viewModel = makeViewModel()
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
        let viewModel = makeViewModel()
        let list = ConfirmScreen(title: "Captures", message: "", confirmTitle: "Yes", icon: .text("x")) { _ in }
        viewModel.push(list)
        viewModel.push(EditorScreen(editor: makeEditor(escapeResponse: { .confirmDiscard }, onSave: { saved = true }),
                                    closesLauncherOnExit: false))
        viewModel.exitEditor()

        viewModel.saveAndExitEditor()

        #expect(viewModel.currentScreen === list)
        #expect(saved)
    }

    @Test func hidingAfterClosingAStandaloneEditorRestoresLauncherSize() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-editor-size-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let env = AppEnvironment(host: DetachedHost(), preferences: .isolated(named: "editor-size-\(UUID().uuidString)"),
                                 supportDirectory: dir, modules: [])
        let controller = LauncherWindowController(environment: env)
        let editor = makeEditor()

        controller.present(editor)
        #expect(controller.panel.styleMask.contains(.resizable))
        #expect(controller.viewModel.contentSize == CGSize(width: 1100, height: 700))

        controller.viewModel.exitEditor()

        #expect(controller.viewModel.contentSize == LauncherWindowController.searchSize)
        #expect(controller.panel.frame.size == LauncherWindowController.searchSize)
        #expect(!controller.panel.styleMask.contains(.resizable))
        #expect(controller.panel.minSize == LauncherWindowController.searchSize)
        #expect(controller.panel.maxSize == LauncherWindowController.searchSize)
        #expect(controller.panel.contentMinSize == LauncherWindowController.searchSize)
        #expect(controller.panel.contentMaxSize == LauncherWindowController.searchSize)
    }
}
