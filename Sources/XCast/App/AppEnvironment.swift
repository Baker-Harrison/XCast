import AppKit
import XCastCore

/// Shared services, created once at launch.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings: AppSettings
    let appIndex: AppIndex
    let clipboard: ClipboardMonitor
    let snippets: SnippetStore
    let quickLinks: QuickLinkStore
    let scripts: ScriptCommandStore
    let frecency: FrecencyRecorder
    let modules: ModuleRegistry
    private(set) var snippetExpander: SnippetExpander?

    /// Set by the app delegate; lets commands open settings or toggle the launcher.
    var openSettings: (SettingsTab?) -> Void = { _ in }

    private init() {
        settings = AppSettings()
        appIndex = AppIndex()
        clipboard = ClipboardMonitor(settings: settings)
        snippets = SnippetStore()
        quickLinks = QuickLinkStore()
        scripts = ScriptCommandStore(settings: settings)
        frecency = FrecencyRecorder()
        modules = ModuleRegistry()
    }

    func bootstrap() {
        try? FileManager.default.createDirectory(at: JSONFileStore.applicationSupport.directory,
                                                 withIntermediateDirectories: true)
        appIndex.reload()
        clipboard.start()
        scripts.prepareDirectory()
        scripts.reload()
        snippetExpander = SnippetExpander(snippets: snippets, settings: settings)
    }
}
