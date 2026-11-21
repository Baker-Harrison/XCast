import Foundation

struct MonitorViewers: Equatable, Sendable {
    var dashboardOpen = false
    var launcherOpen = false
    var launcherFocus: ModuleKind?

    var isOpen: Bool { dashboardOpen || launcherOpen }

    func expanded(dashboard: Set<ModuleKind>) -> Set<ModuleKind> {
        var kinds = dashboardOpen ? dashboard : []
        if launcherOpen, let launcherFocus { kinds.insert(launcherFocus) }
        return kinds
    }
}
