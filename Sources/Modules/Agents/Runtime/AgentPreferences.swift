import Combine
import Foundation
import XCastKit

@MainActor
public final class AgentPreferences: ObservableObject {
    private let store: PreferenceStore

    @Published public var defaultOptions: LaunchOptions { didSet { store.encode(defaultOptions, forKey: Keys.defaultOptions) } }
    @Published public var autoTitles: Bool { didSet { store.set(autoTitles, forKey: Keys.autoTitles) } }
    @Published public var titleModel: String { didSet { store.set(titleModel, forKey: Keys.titleModel) } }
    @Published public var maxConcurrentThreads: Int { didSet { store.set(maxConcurrentThreads, forKey: Keys.maxConcurrent) } }
    @Published public var notifies: Bool { didSet { store.set(notifies, forKey: Keys.notifies) } }
    @Published public var showsInLauncherRoot: Bool { didSet { store.set(showsInLauncherRoot, forKey: Keys.showsInRoot) } }
    @Published public var scanRoots: [String] { didSet { store.set(scanRoots, forKey: Keys.scanRoots) } }
    @Published public var claudePath: String { didSet { store.set(claudePath, forKey: Keys.claudePath) } }
    @Published public var favoriteModels: [String] { didSet { store.set(favoriteModels, forKey: Keys.favorites) } }
    @Published public var idleShutdownMinutes: Int { didSet { store.set(idleShutdownMinutes, forKey: Keys.idleShutdown) } }
    private var optionsByFolder: [String: LaunchOptions]

    enum Keys {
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
    }

    public init(store: PreferenceStore = .standard) {
        self.store = store
        defaultOptions = store.decode(LaunchOptions.self, forKey: Keys.defaultOptions) ?? .standard
        autoTitles = store.contains(Keys.autoTitles) ? store.bool(forKey: Keys.autoTitles) : false
        titleModel = store.string(forKey: Keys.titleModel) ?? "haiku"
        maxConcurrentThreads = store.contains(Keys.maxConcurrent) ? max(1, store.integer(forKey: Keys.maxConcurrent)) : 4
        notifies = store.contains(Keys.notifies) ? store.bool(forKey: Keys.notifies) : true
        showsInLauncherRoot = store.contains(Keys.showsInRoot) ? store.bool(forKey: Keys.showsInRoot) : true
        scanRoots = store.stringArray(forKey: Keys.scanRoots) ?? FolderSuggester.defaultScanRoots
        claudePath = store.string(forKey: Keys.claudePath) ?? ""
        favoriteModels = store.stringArray(forKey: Keys.favorites) ?? []
        idleShutdownMinutes = store.contains(Keys.idleShutdown) ? store.integer(forKey: Keys.idleShutdown) : 10
        optionsByFolder = store.decode([String: LaunchOptions].self, forKey: Keys.optionsByFolder) ?? [:]
    }

    public func options(for folder: String) -> LaunchOptions {
        optionsByFolder[folder] ?? defaultOptions
    }

    public func remember(_ options: LaunchOptions, for folder: String) {
        optionsByFolder[folder] = options
        store.encode(optionsByFolder, forKey: Keys.optionsByFolder)
    }

    public func toggleFavorite(_ model: String) {
        if let index = favoriteModels.firstIndex(of: model) { favoriteModels.remove(at: index) } else { favoriteModels.append(model) }
    }
}
