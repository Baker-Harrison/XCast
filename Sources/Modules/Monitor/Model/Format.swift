import Foundation
import Synchronization

enum Fmt: Sendable {
    private static func scale(_ value: Double, base: Double, units: [String]) -> (Double, Int) {
        var v = value, i = 0
        while v >= base && i < units.count - 1 { v /= base; i += 1 }
        return (v, i)
    }

    static func percent(_ fraction: Double, digits: Int = 0) -> String { String(format: "%.\(digits)f%%", max(0, fraction * 100)) }
    static func bytes(_ value: UInt64) -> String { bytes(Double(value)) }
    static func bytes(_ value: Double, digits: Int = 1) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        let (v, i) = scale(max(0, value), base: 1000, units: units)
        return String(format: "%.\(i == 0 || v >= 100 ? 0 : digits)f %@", v, units[i])
    }
    static func memory(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        let (v, i) = scale(Double(value), base: 1024, units: units)
        return String(format: "%.\(i >= 3 ? 2 : (v >= 100 ? 0 : 1))f %@", v, units[i])
    }
    static func memoryShort(_ value: UInt64) -> String {
        let v = Double(value)
        return v >= 1_073_741_824 ? String(format: "%.1fG", v / 1_073_741_824) : (v >= 1_048_576 ? String(format: "%.0fM", v / 1_048_576) : String(format: "%.0fK", v / 1024))
    }
    static func rate(_ bytesPerSecond: Double, bits: Bool = false, compact: Bool = false) -> String {
        let units = bits ? ["b", "Kb", "Mb", "Gb", "Tb"] : ["B", "KB", "MB", "GB", "TB"]
        let (v, i) = scale(max(0, bytesPerSecond) * (bits ? 8 : 1), base: 1000, units: units)
        return String(format: "%.\(i == 0 || v >= 100 ? 0 : 1)f %@", v, compact ? units[i] : units[i] + "/s")
    }
    static func temperature(_ celsius: Double?, unit: TempUnit, digits: Int = 0) -> String {
        celsius.map { String(format: "%.\(digits)f°", unit == .celsius ? $0 : $0 * 9 / 5 + 32) } ?? "—"
    }
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds)), d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        return d > 0 ? "\(d)d \(h)h \(m)m" : (h > 0 ? "\(h)h \(m)m" : "\(m)m")
    }
    static func minutes(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }
    static func rpm(_ v: Double) -> String { String(format: "%.0f rpm", v) }
    static func number(_ v: Double, digits: Int = 2) -> String { String(format: "%.\(digits)f", v) }
    static func signalWord(_ rssi: Int) -> String { rssi >= -55 ? "Excellent" : (rssi >= -67 ? "Good" : (rssi >= -75 ? "Fair" : "Weak")) }
}

struct History: Equatable, Sendable {
    private(set) var values: [Double] = []
    let capacity: Int
    init(capacity: Int = 90) { self.capacity = capacity }
    mutating func append(_ v: Double) { values.append(v.isFinite ? v : 0); if values.count > capacity { values.removeFirst(values.count - capacity) } }
    var last: Double { values.last ?? 0 }
    var peak: Double { values.max() ?? 0 }
    func average(last n: Int) -> Double { let s = values.suffix(n); return s.isEmpty ? 0 : s.reduce(0, +) / Double(s.count) }
}

enum TimeFormat: Sendable {
    private static let cache = Mutex<[String: DateFormatter]>([:])
    static func string(_ date: Date, format: String, timeZone: TimeZone? = nil) -> String {
        let f = format.isEmpty ? "h:mm a" : format, key = "\(timeZone?.identifier ?? "")|\(f)"
        return cache.withLock { cache in
            if let df = cache[key] { return df.string(from: date) }
            if cache.count >= 24 { cache.removeAll() }
            let df = DateFormatter(); df.locale = .current; if let timeZone { df.timeZone = timeZone }; df.dateFormat = f
            cache[key] = df; return df.string(from: date)
        }
    }
    static func clock(_ date: Date, in tz: TimeZone) -> String {
        string(date, format: DateFormatter.dateFormat(fromTemplate: "EEE j:mm", options: 0, locale: .current) ?? "EEE h:mm a", timeZone: tz)
    }
}
