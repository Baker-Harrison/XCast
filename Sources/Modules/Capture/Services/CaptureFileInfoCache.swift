import Foundation

@MainActor
final class CaptureFileInfoCache {
    private static let lifetime: TimeInterval = 30
    private static let capacity = 2_000
    private var entries: [UUID: (stamp: Date, file: URL, size: String?)] = [:]

    func info(for item: CaptureItem, history: History, now: Date) -> (file: URL, size: String?) {
        if let cached = entries[item.id], now.timeIntervalSince(cached.stamp) < Self.lifetime {
            return (cached.file, cached.size)
        }
        let file = item.savedURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? history.url(item)
        let size = CaptureModule.fileSize(file)
        if entries.count > Self.capacity { entries.removeAll() }
        entries[item.id] = (now, file, size)
        return (file, size)
    }

    func removeAll() { entries.removeAll() }
}
