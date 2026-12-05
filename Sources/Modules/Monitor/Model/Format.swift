import Foundation

enum Fmt: Sendable {
    static func percent(_ fraction: Double, digits: Int = 0) -> String {
        String(format: "%.\(digits)f%%", max(0, fraction * 100))
    }

    static func bytes(_ value: Double, digits: Int = 1) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = max(0, value)
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        if i == 0 { return String(format: "%.0f B", v) }
        return String(format: "%.\(v >= 100 ? 0 : digits)f %@", v, units[i])
    }

    static func bytes(_ value: UInt64) -> String { bytes(Double(value)) }

    static func memory(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(value)
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        let d = i >= 3 ? 2 : (v >= 100 ? 0 : 1)
        return String(format: "%.\(d)f %@", v, units[i])
    }

    static func memoryShort(_ value: UInt64) -> String {
        let v = Double(value)
        if v >= 1_073_741_824 { return String(format: "%.1fG", v / 1_073_741_824) }
        if v >= 1_048_576 { return String(format: "%.0fM", v / 1_048_576) }
        return String(format: "%.0fK", v / 1024)
    }

    static func rate(_ bytesPerSecond: Double, bits: Bool = false, compact: Bool = false) -> String {
        var v = max(0, bytesPerSecond) * (bits ? 8 : 1)
        let units = bits ? ["b", "Kb", "Mb", "Gb", "Tb"] : ["B", "KB", "MB", "GB", "TB"]
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        let suffix = compact ? units[i] : units[i] + "/s"
        return String(format: i == 0 || v >= 100 ? "%.0f %@" : "%.1f %@", v, suffix)
    }

    static func temperature(_ celsius: Double?, unit: TempUnit, digits: Int = 0) -> String {
        guard let c = celsius else { return "—" }
        return String(format: "%.\(digits)f°", unit == .celsius ? c : c * 9 / 5 + 32)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    static func minutes(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func rpm(_ v: Double) -> String { String(format: "%.0f rpm", v) }

    static func number(_ v: Double, digits: Int = 2) -> String { String(format: "%.\(digits)f", v) }

    static func signalWord(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: return "Excellent"
        case (-67)...: return "Good"
        case (-75)...: return "Fair"
        default: return "Weak"
        }
    }
}
