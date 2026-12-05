import AppKit

@MainActor
struct XPDFApplication {
    var locate: @MainActor () -> URL?
    var open: @MainActor (_ files: [URL], _ app: URL) -> Void
    var fileExists: (String) -> Bool

    static let installed: XPDFApplication = {
        var cached: (checked: Date, url: URL?)?
        return XPDFApplication(
            locate: {
                let now = Date()
                if let entry = cached, now.timeIntervalSince(entry.checked) < 15 { return entry.url }
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: XPDFStore.bundleID)
                cached = (now, url)
                return url
            },
            open: { files, app in
                let config = NSWorkspace.OpenConfiguration()
                if files.isEmpty { NSWorkspace.shared.openApplication(at: app, configuration: config) }
                else { NSWorkspace.shared.open(files, withApplicationAt: app, configuration: config) }
            },
            fileExists: { FileManager.default.fileExists(atPath: $0) })
    }()

    enum OpenFailure: String, Error {
        case notInstalled = "XPDF isn't installed"
        case missingFiles = "The PDF has moved or been deleted"
    }

    func open(paths: [String]) -> OpenFailure? {
        guard let app = locate() else { return .notInstalled }
        let files = paths.filter(fileExists).map { URL(fileURLWithPath: $0) }
        guard !files.isEmpty else { return .missingFiles }
        open(files, app)
        return nil
    }
}
