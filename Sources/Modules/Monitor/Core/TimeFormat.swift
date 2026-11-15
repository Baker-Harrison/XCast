import Foundation

enum TimeFormat {
    private static var cache: [String: DateFormatter] = [:]

    /// Formats with a cached DateFormatter (creating one is expensive).
    static func string(_ date: Date, format: String) -> String {
        let f = format.isEmpty ? "h:mm a" : format
        if let df = cache[f] { return df.string(from: date) }
        let df = DateFormatter()
        df.locale = .current
        df.dateFormat = f
        cache[f] = df
        return df.string(from: date)
    }
}
