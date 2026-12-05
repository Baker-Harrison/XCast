import AppKit
import XCastCore
import XCastKit

@MainActor
final class AppEnvironment {
    let host: XCastHosting
    let preferences: PreferenceStore
    let files: JSONFileStore
    let permissions: PermissionCenter
    let context: ModuleContext
    let settings: AppSettings
    let appIndex: AppIndex
    let clipboard: ClipboardMonitor
    let snippets: SnippetStore
    let quickLinks: QuickLinkStore
    let scripts: ScriptCommandStore
    let usage: UsageRecorder
    let modules: ModuleRegistry
    private(set) var snippetExpander: SnippetExpander?

    var openSettings: (SettingsTab?, UUID?) -> Void = { _, _ in }
    var setHotKeyPaused: (Bool) -> Void = { _ in }

    init(host: XCastHosting,
         preferences: PreferenceStore = .standard,
         supportDirectory: URL = JSONFileStore.applicationSupportDirectory,
         modules customModules: [XCastModule]? = nil) {
        self.host = host
        self.preferences = preferences
        self.files = JSONFileStore(directory: supportDirectory)
        self.permissions = PermissionCenter(preferences: preferences)
        self.context = ModuleContext(host: host, permissions: permissions, preferences: preferences, supportDirectory: supportDirectory)
        self.settings = AppSettings(defaults: preferences)
        self.appIndex = AppIndex()
        self.clipboard = ClipboardMonitor(settings: settings, files: files)
        self.snippets = SnippetStore(store: files)
        self.quickLinks = QuickLinkStore(store: files)
        self.scripts = ScriptCommandStore(settings: settings)
        self.usage = UsageRecorder(settings: settings, files: files, previousApp: { [weak host] in host?.previousApp() })
        self.modules = ModuleRegistry(context: context, modules: customModules)
    }

    func bootstrap() {
        try? FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        appIndex.reload()
        clipboard.start()
        scripts.prepareDirectory()
        scripts.reload()
        snippetExpander = SnippetExpander(snippets: snippets, settings: settings, context: context)
    }
}
