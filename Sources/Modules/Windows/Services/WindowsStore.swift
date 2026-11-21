import Combine
import Foundation
import XCastKit

@MainActor
@dynamicMemberLookup
final class Store: ObservableObject {
    let settings: SettingsStore<WindowsSettings>
    @Published var recordingShortcut = false
    private var forwarding: AnyCancellable?

    init(preferences: PreferenceStore, legacy: @escaping () -> PreferenceStore? = { PreferenceStore.suite(named: WindowsSettings.legacyDomain) }) {
        settings = SettingsStore(key: WindowsSettings.key, defaults: WindowsSettings(), preferences: preferences,
                                 migrations: [WindowsSettings.perKeyMigration(legacy: legacy)])
        forwarding = settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    subscript<Value>(dynamicMember keyPath: WritableKeyPath<WindowsSettings, Value>) -> Value {
        get { settings.value[keyPath: keyPath] }
        set { settings.value[keyPath: keyPath] = newValue }
    }

    var value: WindowsSettings { settings.value }

    func publisher<Value: Equatable>(_ keyPath: KeyPath<WindowsSettings, Value>) -> AnyPublisher<Value, Never> {
        settings.$value.map(keyPath).removeDuplicates().eraseToAnyPublisher()
    }

    func commands(_ axis: Axis) -> [Command] { settings.value.commands(axis) }
    func command(_ stableID: String, axis: Axis) -> Command? { settings.value.command(stableID, axis: axis) }
    func update(_ stableID: String, _ change: (inout Command) -> Void) { settings.value.update(stableID, change) }
    func isIgnored(_ bundleID: String?) -> Bool { settings.value.isIgnored(bundleID) }
    func toggleIgnored(_ bundleID: String) { settings.value.toggleIgnored(bundleID) }
    func resetCommands() { settings.value.resetCommands() }
    func resetPreferences() { settings.value.resetPreferences() }
}
