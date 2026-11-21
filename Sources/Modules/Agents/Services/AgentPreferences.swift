import Combine
import Foundation
import XCastKit

public struct AgentSettings: Codable, Equatable, Sendable {
    public var defaultOptions = LaunchOptions.standard
    public var autoTitles = false
    public var titleModel = "haiku"
    public var maxConcurrentThreads = 4
    public var notifies = true
    public var showsInLauncherRoot = true
    public var scanRoots = FolderSuggester.defaultScanRoots
    public var claudePath = ""
    public var favoriteModels: [String] = []
    public var idleShutdownMinutes = 10
    public var optionsByFolder: [String: LaunchOptions] = [:]

    public init() {}

    static let key = "agents.settings.v1"

    enum PerKey {
        static let defaultOptions = "agents.defaultOptions"
        static let autoTitles = "agents.autoTitles"
        static let titleModel = "agents.titleModel"
        static let maxConcurrent = "agents.maxConcurrent"
        static let notifies = "agents.notifies"
        static let showsInRoot = "agents.showsInLauncherRoot"
        static let scanRoots = "agents.scanRoots"
        static let claudePath = "agents.claudePath"
        static let favorites = "agents.favoriteModels"
        static let idleShutdown = "agents.idleShutdownMinutes"
        static let optionsByFolder = "agents.optionsByFolder"
        static let all = [defaultOptions, autoTitles, titleModel, maxConcurrent, notifies, showsInRoot, scanRoots,
                          claudePath, favorites, idleShutdown, optionsByFolder]
    }

    init(perKey store: PreferenceStore) {
        let defaults = AgentSettings()
        defaultOptions = store.decode(LaunchOptions.self, forKey: PerKey.defaultOptions) ?? defaults.defaultOptions
        autoTitles = store.contains(PerKey.autoTitles) ? store.bool(forKey: PerKey.autoTitles) : defaults.autoTitles
        titleModel = store.string(forKey: PerKey.titleModel) ?? defaults.titleModel
        maxConcurrentThreads = store.contains(PerKey.maxConcurrent) ? max(1, store.integer(forKey: PerKey.maxConcurrent)) : defaults.maxConcurrentThreads
        notifies = store.contains(PerKey.notifies) ? store.bool(forKey: PerKey.notifies) : defaults.notifies
        showsInLauncherRoot = store.contains(PerKey.showsInRoot) ? store.bool(forKey: PerKey.showsInRoot) : defaults.showsInLauncherRoot
        scanRoots = store.stringArray(forKey: PerKey.scanRoots) ?? defaults.scanRoots
        claudePath = store.string(forKey: PerKey.claudePath) ?? defaults.claudePath
        favoriteModels = store.stringArray(forKey: PerKey.favorites) ?? defaults.favoriteModels
        idleShutdownMinutes = store.contains(PerKey.idleShutdown) ? store.integer(forKey: PerKey.idleShutdown) : defaults.idleShutdownMinutes
        optionsByFolder = store.decode([String: LaunchOptions].self, forKey: PerKey.optionsByFolder) ?? defaults.optionsByFolder
    }

    static var perKeyMigration: SettingsMigration<AgentSettings> {
        SettingsMigration { store, _ in PerKey.all.contains(where: store.contains) ? AgentSettings(perKey: store) : nil }
    }
}

@MainActor
@dynamicMemberLookup
public final class AgentPreferences: ObservableObject {
    let settings: SettingsStore<AgentSettings>
    private var forwarding: AnyCancellable?

    public init(store: PreferenceStore) {
        settings = SettingsStore(key: AgentSettings.key, defaults: AgentSettings(), preferences: store,
                                 migrations: [AgentSettings.perKeyMigration])
        forwarding = settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    public subscript<Value>(dynamicMember keyPath: WritableKeyPath<AgentSettings, Value>) -> Value {
        get { settings.value[keyPath: keyPath] }
        set { settings.value[keyPath: keyPath] = newValue }
    }

    public func options(for folder: String) -> LaunchOptions {
        settings.value.optionsByFolder[folder] ?? settings.value.defaultOptions
    }

    public func remember(_ options: LaunchOptions, for folder: String) {
        settings.value.optionsByFolder[folder] = options
    }

    public func toggleFavorite(_ model: String) {
        if let index = settings.value.favoriteModels.firstIndex(of: model) {
            settings.value.favoriteModels.remove(at: index)
        } else {
            settings.value.favoriteModels.append(model)
        }
    }
}
