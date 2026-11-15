import SwiftUI

enum Palette {
    static let cpuUser = Color(red: 0.29, green: 0.56, blue: 1.0)
    static let cpuSystem = Color(red: 1.0, green: 0.38, blue: 0.40)
    static let gpu = Color(red: 0.62, green: 0.42, blue: 1.0)
    static let memApp = Color(red: 0.98, green: 0.71, blue: 0.20)
    static let memWired = Color(red: 1.0, green: 0.42, blue: 0.36)
    static let memCompressed = Color(red: 0.75, green: 0.45, blue: 0.95)
    static let memCached = Color(red: 0.45, green: 0.72, blue: 0.95)
    static let netIn = Color(red: 0.20, green: 0.74, blue: 0.98)
    static let netOut = Color(red: 1.0, green: 0.52, blue: 0.30)
    static let diskRead = Color(red: 0.30, green: 0.80, blue: 0.55)
    static let diskWrite = Color(red: 0.98, green: 0.45, blue: 0.55)
    static let good = Color(red: 0.25, green: 0.80, blue: 0.45)
    static let warn = Color(red: 1.0, green: 0.75, blue: 0.20)
    static let bad = Color(red: 1.0, green: 0.33, blue: 0.33)

    /// Green → yellow → red for a 0...1 load fraction.
    static func load(_ f: Double) -> Color {
        if f < 0.6 { return good }
        if f < 0.85 { return warn }
        return bad
    }

    static func temperature(_ c: Double?) -> Color {
        guard let c else { return .secondary }
        if c < 60 { return good }
        if c < 85 { return warn }
        return bad
    }

    static func pressure(_ level: Int) -> Color {
        switch level {
        case 4: return bad
        case 2: return warn
        default: return good
        }
    }

    static func hex(_ s: String) -> Color {
        var v: UInt64 = 0
        Scanner(string: s.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

extension Font {
    static let menuValue = Font.system(size: 12, weight: .medium).monospacedDigit()
    static let menuSmall = Font.system(size: 9, weight: .semibold).monospacedDigit()
    static let statBig = Font.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit()
}
