import Foundation
import Synchronization

enum TimeFormat: Sendable {
    private static let cache = Mutex<[String: DateFormatter]>([:])
    private static let maxCacheEntries = 16

    static func string(_ date: Date, format: String) -> String {
        let f = format.isEmpty ? "h:mm a" : format
        return cache.withLock { cache in
            if let df = cache[f] { return df.string(from: date) }
            if cache.count >= maxCacheEntries { cache.removeAll() }
            let df = DateFormatter()
            df.locale = .current
            df.dateFormat = f
            cache[f] = df
            return df.string(from: date)
        }
    }
}
