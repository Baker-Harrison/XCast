import XCastKit

final class EditorScreen: LauncherScreen {
    let editor: HostedEditor
    let closesLauncherOnExit: Bool
    var onUpdate: (() -> Void)?
    var title: String { editor.title }
    var searchPlaceholder: String { editor.title }
    var hostedEditor: HostedEditor? { editor }

    init(editor: HostedEditor, closesLauncherOnExit: Bool) {
        self.editor = editor
        self.closesLauncherOnExit = closesLauncherOnExit
    }

    func sections(for query: String) -> [ResultSection] { [] }

    func didDisappear() { editor.close() }
}
