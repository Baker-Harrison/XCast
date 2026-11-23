import SwiftUI
import XCastKit

@MainActor
final class WorkspaceScreen: LauncherScreen {
    let workspace: ModuleWorkspace
    let moduleID: String?
    let cachedView: AnyView
    var onUpdate: (() -> Void)?

    var title: String { workspace.title }
    var searchPlaceholder: String { workspace.title }
    var moduleWorkspace: ModuleWorkspace? { workspace }
    var workspaceView: AnyView? { cachedView }

    init(workspace: ModuleWorkspace, moduleID: String?) {
        self.workspace = workspace
        self.moduleID = moduleID
        self.cachedView = workspace.makeView()
    }

    func didAppear() {
        workspace.onAppear?()
    }

    func didDisappear() {
        workspace.onDisappear?()
    }

    func sections(for query: String) -> [ResultSection] { [] }
}
