import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCastKit

enum FocusColor {
    static let pink = Color(red: 252 / 255, green: 98 / 255, blue: 124 / 255)
    static let mint = Color(red: 164 / 255, green: 244 / 255, blue: 224 / 255)
    static let statsPink = Color(red: 255 / 255, green: 88 / 255, blue: 118 / 255)
    static let statsMint = Color(red: 158 / 255, green: 242 / 255, blue: 222 / 255)
    static let trackLight = Color(red: 253 / 255, green: 238 / 255, blue: 236 / 255)
    static let trackDark = Color(red: 86 / 255, green: 54 / 255, blue: 62 / 255)
    static let goal = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)

    static func background(dark: Bool) -> NSColor {
        dark ? NSColor(srgbRed: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 1) : .white
    }
}

extension AppearanceMode {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}
