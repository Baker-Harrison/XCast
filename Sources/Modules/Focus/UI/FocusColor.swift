import AppKit
import SwiftUI

enum FocusColor {
    static let mint = Color(red: 164 / 255, green: 244 / 255, blue: 224 / 255)
}

extension AppearanceMode {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
