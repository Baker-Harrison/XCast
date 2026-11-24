import SwiftUI
import XCastKit

enum Palette {
    static let cpuUser = XCastStatus.telemetry
    static let cpuSystem = Color(red: 0.92, green: 0.36, blue: 0.34)
    static let gpu = Color(red: 0.55, green: 0.45, blue: 0.95)
    static let memApp = XCastStatus.telemetry
    static let memWired = Color(red: 0.92, green: 0.42, blue: 0.36)
    static let memCompressed = Color(red: 0.68, green: 0.48, blue: 0.92)
    static let memCached = Color(red: 0.46, green: 0.68, blue: 0.88)
    static let netIn = XCastStatus.telemetry
    static let netOut = Color(red: 0.92, green: 0.56, blue: 0.32)
    static let diskRead = XCastStatus.nominal
    static let diskWrite = Color(red: 0.90, green: 0.44, blue: 0.50)
    static let good = XCastStatus.nominal
    static let warn = XCastStatus.elevated
    static let bad = XCastStatus.critical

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
