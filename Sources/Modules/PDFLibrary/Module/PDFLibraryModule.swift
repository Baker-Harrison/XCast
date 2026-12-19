import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class PDFLibraryModule: XCastModule {
    public let id = "pdfs"
    public let name = "PDF Library"
    public let summary = "Find recent PDFs and Study Sets from XPDF in the launcher and open them where you left off."
    public let symbol = "books.vertical.fill"
    public let color = Color.brown

    let context: ModuleContext
    let store: XPDFStore
    let app: XPDFApplication
    let settings: SettingsStore<PDFLibrarySettings>
    private lazy var menu = PDFLibraryMenu(module: self)

    public convenience init(context: ModuleContext) {
        self.init(context: context, store: XPDFStore(), app: .installed)
    }

    init(context: ModuleContext, store: XPDFStore, app: XPDFApplication) {
        self.context = context
        self.store = store
        self.app = app
        settings = SettingsStore(key: "pdfs.settings.v1", defaults: PDFLibrarySettings(), preferences: context.preferences,
                                 migrations: [Self.perKeyMigration])
    }

    static let perKeyMigration = SettingsMigration<PDFLibrarySettings> { preferences, _ in
        guard preferences.contains("pdfs.showInSearch") || preferences.contains("pdfs.accessed") else { return nil }
        return PDFLibrarySettings(showInSearch: preferences.object(forKey: "pdfs.showInSearch") as? Bool ?? true,
                                  hasAccessed: preferences.bool(forKey: "pdfs.accessed"))
    }

    public func start() {
        guard settings.value.showInSearch, settings.value.hasAccessed else { return }
        store.refreshSearch { [weak self] in self?.context.host.refreshLauncherSearch() }
    }

    public func stop() { store.stopRefreshing() }

    private static let keywords = ["pdf", "xpdf", "read", "study", "textbook", "document"]

    public func commands() -> [ModuleCommand] {
        guard let appURL = app.locate() else { return [] }
        return [
            ModuleCommand(id: "recent", title: "Recent PDFs", subtitle: "XPDF", icon: .symbol("doc.richtext.fill", color),
                          keywords: Self.keywords + ["recent", "open"],
                          action: .list(title: "Recent PDFs", placeholder: "Search recent PDFs…") { [weak self] in
                              guard let self else { return [] }
                              self.markAccessed()
                              return self.store.recents().map { self.pdfCommand($0) }
                          }),
            ModuleCommand(id: "sets", title: "Open Study Set", subtitle: "XPDF", icon: .symbol("square.grid.2x2.fill", color),
                          keywords: Self.keywords + ["set", "session", "workspace"],
                          action: .list(title: "Study Sets", placeholder: "Search Study Sets…") { [weak self] in
                              guard let self else { return [] }
                              self.markAccessed()
                              return self.store.studySets().map(self.setCommand)
                          }),
            ModuleCommand(id: "open-app", title: "Open XPDF", icon: .fileIcon(appURL.path, fallback: "doc.text.fill", color),
                          keywords: Self.keywords,
                          action: .run { [app] in
                              app.open([], appURL)
                              return nil
                          }),
        ]
    }

    public func results(for query: String) -> [ModuleCommand] {
        guard settings.value.searches(query), app.locate() != nil else { return [] }
        let snapshot = store.searchSnapshot { [weak self] in self?.context.host.refreshLauncherSearch() }
        let matches = snapshot.matching(query)
        return matches.studySets.map(setCommand) + matches.recents.map { pdfCommand($0, usesFileIcon: false) }
    }

    func markAccessed() {
        settings.update { $0.hasAccessed = true }
    }

    func open(_ paths: [String]) -> String? {
        app.open(paths: paths)?.rawValue
    }

    private func pdfCommand(_ pdf: RecentPDF, usesFileIcon: Bool = true) -> ModuleCommand {
        let path = pdf.path
        return ModuleCommand(
            id: "pdf-\(pdf.id)", title: pdf.name, subtitle: pdf.subtitle,
            icon: .fileIcon(usesFileIcon && app.fileExists(path) ? path : nil, fallback: "doc.richtext", color),
            keywords: ["pdf", URL(fileURLWithPath: path).lastPathComponent],
            action: .run { [weak self] in self?.open([path]) })
            .accessory("PDF")
            .detailView { AnyView(ReadingPreview(document: pdf)) }
            .extraActions([
                ModuleAction("Reveal in Finder", symbol: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    return nil
                },
                ModuleAction("Open in Default App", symbol: "arrow.up.forward.app") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    return nil
                },
                ModuleAction("Copy Path", symbol: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                    return "Copied path"
                },
            ])
    }

    private func setCommand(_ set: StudySet) -> ModuleCommand {
        ModuleCommand(id: "set-\(set.id)", title: set.name, subtitle: set.subtitle,
                      icon: .symbol("square.grid.2x2.fill", color), keywords: ["study set"] + set.documentNames,
                      action: .run { [weak self] in self?.open(set.paths) })
            .accessory("Study Set")
            .detailView { [app] in
                AnyView(ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(set.name).font(.title2.bold())
                        ForEach(Array(set.paths.enumerated()), id: \.offset) { _, path in
                            let present = app.fileExists(path)
                            Label(URL(fileURLWithPath: path).lastPathComponent,
                                  systemImage: present ? "doc.richtext" : "exclamationmark.triangle")
                                .foregroundStyle(present ? Color.primary : .orange)
                            if !present { Text("Unavailable · Skipped when opening").font(.caption).foregroundStyle(.secondary) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                })
            }
    }

    public func menuItems() -> [NSMenuItem] {
        guard app.locate() != nil else { return [] }
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let submenu = NSMenu()
        submenu.delegate = menu
        item.submenu = submenu
        return [item]
    }

    public func settingsView() -> AnyView? {
        AnyView(PDFLibrarySettingsView(store: store, app: app, settings: settings))
    }
}
