import Foundation
import os

public enum CorruptFileQuarantine {
    private static let log = Logger(subsystem: "app.xcast", category: "storage")

    @discardableResult
    public static func quarantine(_ url: URL, reason: Error, date: Date = Date()) -> URL? {
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt-\(Int(date.timeIntervalSince1970))")
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: url, to: destination)
            log.error("Quarantined unreadable \(url.lastPathComponent, privacy: .public): \(reason.localizedDescription, privacy: .public)")
            return destination
        } catch {
            log.error("Could not quarantine \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
