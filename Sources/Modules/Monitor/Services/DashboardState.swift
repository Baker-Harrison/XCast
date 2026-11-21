import Combine
import Foundation
import XCastKit

struct DashboardLayout: Codable, Equatable {
    var expanded: Set<ModuleKind> = []

    static let key = "monitor.dashboard.v1"
    static let perKey = "monitor.dashboard.expanded"
    static let legacyKey = "statline.dashboard.expanded"

    static func perKeyMigration(legacyDomain: String) -> SettingsMigration<DashboardLayout> {
        SettingsMigration { preferences, _ in
            let stored = preferences.stringArray(forKey: perKey)
                ?? PreferenceStore.suite(named: legacyDomain)?.stringArray(forKey: legacyKey)
            return stored.map { DashboardLayout(expanded: Set($0.compactMap(ModuleKind.init(rawValue:)))) }
        }
    }
}

@MainActor
final class DashboardState: ObservableObject {
    private let layout: SettingsStore<DashboardLayout>
    private var forwarding: AnyCancellable?

    init(preferences: PreferenceStore) {
        layout = SettingsStore(key: DashboardLayout.key, defaults: DashboardLayout(), preferences: preferences,
                               migrations: [DashboardLayout.perKeyMigration(legacyDomain: MonitorServices.legacyDomain)])
        forwarding = layout.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    var expanded: Set<ModuleKind> {
        get { layout.value.expanded }
        set { layout.value.expanded = newValue }
    }

    var expandedChanges: AnyPublisher<Set<ModuleKind>, Never> {
        layout.$value.map(\.expanded).removeDuplicates().eraseToAnyPublisher()
    }

    func toggle(_ kind: ModuleKind) {
        if expanded.contains(kind) { expanded.remove(kind) } else { expanded.insert(kind) }
    }
}
