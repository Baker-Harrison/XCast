import AppKit
import Combine
import XCastCore
import XCastKit

@MainActor
final class AppSettings: ObservableObject {
    private let defaults: PreferenceStore

    @Published var shortcutUnavailable = false
    @Published var launcherHotKey: HotKeyCombo { didSet { defaults.encode(launcherHotKey, forKey: "launcherHotKey") } }
    @Published var clipboardHistoryEnabled: Bool { didSet { defaults.set(clipboardHistoryEnabled, forKey: "clipboardHistoryEnabled") } }
    @Published var clipboardHistoryLimit: Int { didSet { defaults.set(clipboardHistoryLimit, forKey: "clipboardHistoryLimit") } }
    @Published var clipboardCapturesImages: Bool { didSet { defaults.set(clipboardCapturesImages, forKey: "clipboardCapturesImages") } }
    @Published var clipboardIgnoredApps: String { didSet { defaults.set(clipboardIgnoredApps, forKey: "clipboardIgnoredApps") } }
    @Published var snippetExpansionEnabled: Bool { didSet { defaults.set(snippetExpansionEnabled, forKey: "snippetExpansionEnabled") } }
    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var scriptDirectoryPath: String { didSet { defaults.set(scriptDirectoryPath, forKey: "scriptDirectoryPath") } }
    @Published var fileSearchInHomeOnly: Bool { didSet { defaults.set(fileSearchInHomeOnly, forKey: "fileSearchInHomeOnly") } }
    @Published var personalizedRankingEnabled: Bool { didSet { defaults.set(personalizedRankingEnabled, forKey: "personalizedRankingEnabled") } }

    static var defaultScriptDirectory: String {
        JSONFileStore.applicationSupportDirectory.appendingPathComponent("Script Commands", isDirectory: true).path
    }

    init(defaults: PreferenceStore = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "clipboardHistoryEnabled": true, "clipboardHistoryLimit": 300,
            "clipboardCapturesImages": true, "snippetExpansionEnabled": false,
            "showMenuBarIcon": true, "fileSearchInHomeOnly": true, "personalizedRankingEnabled": true
        ])
        launcherHotKey = defaults.decode(HotKeyCombo.self, forKey: "launcherHotKey") ?? .defaultLauncher
        clipboardHistoryEnabled = defaults.bool(forKey: "clipboardHistoryEnabled")
        clipboardHistoryLimit = defaults.integer(forKey: "clipboardHistoryLimit")
        clipboardCapturesImages = defaults.bool(forKey: "clipboardCapturesImages")
        clipboardIgnoredApps = defaults.string(forKey: "clipboardIgnoredApps") ?? ""
        snippetExpansionEnabled = defaults.bool(forKey: "snippetExpansionEnabled")
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        scriptDirectoryPath = defaults.string(forKey: "scriptDirectoryPath") ?? Self.defaultScriptDirectory
        fileSearchInHomeOnly = defaults.bool(forKey: "fileSearchInHomeOnly")
        personalizedRankingEnabled = defaults.bool(forKey: "personalizedRankingEnabled")
    }
}
