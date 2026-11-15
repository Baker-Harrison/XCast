import AppKit
import SwiftUI
import XCastKit

/// Connects XCast to XPDF, which stays its own app: recent PDFs and Study Sets
/// become launcher results, opened in XPDF exactly where you left off.
@MainActor
public final class PDFLibraryModule: XCastModule {
    public let id = "pdfs"
    public let name = "PDF Library"
    public let summary = "Find recent PDFs and Study Sets from XPDF in the launcher and open them where you left off."
    public let symbol = "books.vertical.fill"
    public let color = Color.brown

    private let store = XPDFStore()
    private var defaults: UserDefaults { .standard }
    private var showInSearch: Bool { defaults.object(forKey: "pdfs.showInSearch") as? Bool ?? true }
    /// XPDF's data sits in its sandbox container, and macOS asks before another app reads it.
    /// Nothing is read until the user opens Recent PDFs or Study Sets themselves, so that
    /// question only ever comes up in context.
    fileprivate var hasAccessed: Bool {
        get { defaults.bool(forKey: "pdfs.accessed") }
        set { defaults.set(newValue, forKey: "pdfs.accessed") }
    }

    public nonisolated init() {}

    public func start() {}
    public func stop() {}

    // MARK: Launcher

    public func commands() -> [ModuleCommand] {
        guard store.appURL != nil else { return [] }
        let keywords = ["pdf", "xpdf", "read", "study", "textbook", "document"]
        var list = [
            ModuleCommand(id: "recent", title: "Recent PDFs", subtitle: "XPDF", symbol: "doc.richtext.fill", color: color,
                          keywords: keywords + ["recent", "open"],
                          action: .list(title: "Recent PDFs", placeholder: "Search recent PDFs…") { [weak self] in
                              guard let self else { return [] }
                              self.hasAccessed = true
                              return self.store.recents().map(self.pdfCommand)
                          }),
        ]
        do {
            list.append(ModuleCommand(id: "sets", title: "Open Study Set", subtitle: "XPDF", symbol: "square.grid.2x2.fill",
                                      color: color, keywords: keywords + ["set", "session", "workspace"],
                                      action: .list(title: "Study Sets", placeholder: "Search Study Sets…") { [weak self] in
                                          guard let self else { return [] }
                                          self.hasAccessed = true
                                          return self.store.studySets().map(self.setCommand)
                                      }))
        }
        if let app = store.appURL {
            list.append(ModuleCommand(id: "open-app", title: "Open XPDF", symbol: "doc.text.fill", color: color,
                                      iconPath: app.path, keywords: keywords,
                                      action: .run {
                                          NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                                          return nil
                                      }))
        }
        return list
    }

    /// Typing part of a PDF or Study Set name finds it from the main search.
    public func results(for query: String) -> [ModuleCommand] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard showInSearch, hasAccessed, q.count >= 3, store.appURL != nil else { return [] }
        let sets = store.studySets().filter { $0.name.lowercased().contains(q) }.prefix(2).map(setCommand)
        let pdfs = store.recents().filter { $0.name.lowercased().contains(q) }.prefix(3).map(pdfCommand)
        return Array(sets) + Array(pdfs)
    }

    private func pdfCommand(_ pdf: XPDFStore.PDF) -> ModuleCommand {
        let path = pdf.path
        let folder = (URL(fileURLWithPath: path).deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        var subtitle = folder
        if let page = pdf.page { subtitle = "Page \(page + 1) · " + folder }
        return ModuleCommand(
            id: "pdf-\(pdf.id)", title: pdf.name, subtitle: subtitle, symbol: "doc.richtext", color: color,
            iconPath: FileManager.default.fileExists(atPath: path) ? path : nil,
            keywords: ["pdf", URL(fileURLWithPath: path).lastPathComponent], accessory: "PDF",
            action: .run { [weak self] in self?.open([path]) },
            extraActions: [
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

    private func setCommand(_ set: XPDFStore.StudySet) -> ModuleCommand {
        let names = set.paths.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
        return ModuleCommand(
            id: "set-\(set.id)", title: set.name,
            subtitle: "\(set.paths.count) PDF\(set.paths.count == 1 ? "" : "s") · " + names.joined(separator: ", "),
            symbol: "square.grid.2x2.fill", color: color, keywords: ["study set"] + names, accessory: "Study Set",
            action: .run { [weak self] in self?.open(set.paths) },
            detail: names.joined(separator: "\n"))
    }

    private func open(_ paths: [String]) -> String? {
        guard let app = store.appURL else { return "XPDF isn't installed" }
        let urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return "The PDF has moved or been deleted" }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        return nil
    }

    // MARK: Menu and settings

    public func menuItems() -> [NSMenuItem] {
        guard store.appURL != nil else { return [] }
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let menu = NSMenu()
        menu.delegate = menuFiller
        item.submenu = menu
        return [item]
    }

    private lazy var menuFiller = MenuFiller(module: self)

    final class MenuFiller: NSObject, NSMenuDelegate {
        weak var module: PDFLibraryModule?
        init(module: PDFLibraryModule) { self.module = module }

        func menuNeedsUpdate(_ menu: NSMenu) {
            MainActor.assumeIsolated {
                menu.removeAllItems()
                guard let module else { return }
                guard module.hasAccessed else {
                    let item = NSMenuItem(title: "Show Recent PDFs…", action: #selector(showRecents), keyEquivalent: "")
                    item.target = self
                    menu.addItem(item)
                    return
                }
                let sets = module.store.studySets()
                if !sets.isEmpty {
                    menu.addItem(Self.header("Study Sets"))
                    for set in sets { menu.addItem(Self.item(set.name, paths: set.paths, target: self)) }
                    menu.addItem(.separator())
                }
                menu.addItem(Self.header("Recent PDFs"))
                let recents = module.store.recents().prefix(10)
                if recents.isEmpty { menu.addItem(Self.header("None yet")) }
                for pdf in recents { menu.addItem(Self.item(pdf.name, paths: [pdf.path], target: self)) }
            }
        }

        private static func header(_ title: String) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        }

        private static func item(_ title: String, paths: [String], target: MenuFiller) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(openPaths(_:)), keyEquivalent: "")
            item.target = target
            item.representedObject = paths
            return item
        }

        @objc private func showRecents() {
            MainActor.assumeIsolated { module?.hasAccessed = true }
            XCastHost.showLauncher()
        }

        @objc private func openPaths(_ sender: NSMenuItem) {
            guard let paths = sender.representedObject as? [String] else { return }
            MainActor.assumeIsolated { _ = module?.open(paths) }
        }
    }

    public func settingsView() -> AnyView? {
        AnyView(PDFLibrarySettingsView(store: store))
    }
}

struct PDFLibrarySettingsView: View {
    let store: XPDFStore
    @AppStorage("pdfs.showInSearch") private var showInSearch = true

    var body: some View {
        Form {
            Section {
                LabeledContent("XPDF") {
                    if let app = store.appURL {
                        Text((app.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                    } else {
                        Text("Not installed").foregroundStyle(.secondary)
                    }
                }
                if UserDefaults.standard.bool(forKey: "pdfs.accessed") {
                    LabeledContent("Recent PDFs", value: "\(store.recents().count)")
                    LabeledContent("Study Sets", value: "\(store.studySets().count)")
                }
            } footer: {
                Text("XPDF stays its own app. XCast reads its recent files and Study Sets, and opens them in XPDF. The first time, macOS may ask whether XCast can access XPDF's data.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show matching PDFs and Study Sets in the main search", isOn: $showInSearch)
            }
        }
        .formStyle(.grouped)
    }
}
