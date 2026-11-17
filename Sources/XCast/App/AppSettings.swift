import AppKit
import Combine
import XCastCore
import XCastKit

extension Notification.Name {
    static let xcastHotKeyChanged = Notification.Name("XCastHotKeyChanged")
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = PreferenceStore.standard

    @Published var launcherHotKey: HotKeyCombo {
        didSet {
            if let data = try? JSONEncoder().encode(launcherHotKey) { defaults.set(data, forKey: Keys.hotKey) }
            NotificationCenter.default.post(name: .xcastHotKeyChanged, object: nil)
        }
    }
    @Published var clipboardHistoryEnabled: Bool {
        didSet { defaults.set(clipboardHistoryEnabled, forKey: Keys.clipboardEnabled) }
    }
    @Published var clipboardHistoryLimit: Int {
        didSet { defaults.set(clipboardHistoryLimit, forKey: Keys.clipboardLimit) }
    }
    @Published var clipboardCapturesImages: Bool {
        didSet { defaults.set(clipboardCapturesImages, forKey: Keys.clipboardImages) }
    }
    @Published var clipboardIgnoredApps: String {
        didSet { defaults.set(clipboardIgnoredApps, forKey: Keys.clipboardIgnoredApps) }
    }
    @Published var snippetExpansionEnabled: Bool {
        didSet { defaults.set(snippetExpansionEnabled, forKey: Keys.snippetExpansion) }
    }
    @Published var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: Keys.menuBarIcon) }
    }
    @Published var scriptDirectoryPath: String {
        didSet { defaults.set(scriptDirectoryPath, forKey: Keys.scriptDirectory) }
    }
    @Published var fileSearchInHomeOnly: Bool {
        didSet { defaults.set(fileSearchInHomeOnly, forKey: Keys.fileSearchHome) }
    }

    @Published var personalizedRankingEnabled: Bool {
        didSet { defaults.set(personalizedRankingEnabled, forKey: Keys.personalizedRanking) }
    }

    private enum Keys {
        static let hotKey = "launcherHotKey"
        static let clipboardEnabled = "clipboardHistoryEnabled"
        static let clipboardLimit = "clipboardHistoryLimit"
        static let clipboardImages = "clipboardCapturesImages"
        static let clipboardIgnoredApps = "clipboardIgnoredApps"
        static let snippetExpansion = "snippetExpansionEnabled"
        static let menuBarIcon = "showMenuBarIcon"
        static let scriptDirectory = "scriptDirectoryPath"
        static let fileSearchHome = "fileSearchInHomeOnly"
        static let personalizedRanking = "personalizedRankingEnabled"
    }

    static var defaultScriptDirectory: String {
        JSONFileStore.applicationSupport.directory.appendingPathComponent("Script Commands", isDirectory: true).path
    }

    init() {
        defaults.register(defaults: [
            Keys.clipboardEnabled: true,
            Keys.clipboardLimit: 300,
            Keys.clipboardImages: true,
            Keys.snippetExpansion: false,
            Keys.menuBarIcon: true,
            Keys.fileSearchHome: true,
            Keys.personalizedRanking: true
        ])
        if let data = defaults.data(forKey: Keys.hotKey),
        let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            launcherHotKey = combo
        } else {
            launcherHotKey = .defaultLauncher
        }
        clipboardHistoryEnabled = defaults.bool(forKey: Keys.clipboardEnabled)
        clipboardHistoryLimit = defaults.integer(forKey: Keys.clipboardLimit)
        clipboardCapturesImages = defaults.bool(forKey: Keys.clipboardImages)
        clipboardIgnoredApps = defaults.string(forKey: Keys.clipboardIgnoredApps) ?? ""
        snippetExpansionEnabled = defaults.bool(forKey: Keys.snippetExpansion)
        showMenuBarIcon = defaults.bool(forKey: Keys.menuBarIcon)
        scriptDirectoryPath = defaults.string(forKey: Keys.scriptDirectory) ?? AppSettings.defaultScriptDirectory
        fileSearchInHomeOnly = defaults.bool(forKey: Keys.fileSearchHome)
        personalizedRankingEnabled = defaults.bool(forKey: Keys.personalizedRanking)
    }
}
