import AppKit

@MainActor
struct XPDFApplication {
    var locate: () -> URL?
    var open: (_ files: [URL], _ app: URL) -> Void
    var fileExists: (String) -> Bool

    static let installed = XPDFApplication(
        locate: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: XPDFStore.bundleID) },
        open: { files, app in
            if files.isEmpty {
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
        },
        fileExists: { FileManager.default.fileExists(atPath: $0) })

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
