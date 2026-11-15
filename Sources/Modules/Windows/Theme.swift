import SwiftUI
import AppKit

/// Named colors read from the original app's asset catalog (light / dark).
enum Theme {
    private static func dyn(_ light: (CGFloat, CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let d = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = d ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }
    private static func g(_ v: CGFloat, _ a: CGFloat = 1) -> (CGFloat, CGFloat, CGFloat, CGFloat) { (v, v, v, a) }

    static let background = dyn(g(0.965), g(0.157))
    static let lightBackground = dyn(g(0.98), g(0.196))
    static let listBackground = dyn(g(0.933), g(0.184))
    static let toolbar = dyn(g(0.98), g(0.129))
    static let border = dyn(g(0.894), g(0.282))
    static let divider = dyn(g(0.82), g(0.32))
    static let control = Color(nsColor: NSColor(srgbRed: 0.718, green: 0.718, blue: 0.718, alpha: 1))
    static let shortcutField = dyn(g(0.988), g(0.259))
    static let listItemHover = dyn(g(0, 0.06), g(1, 0.06))
    static let sidebarIcon = dyn(g(0.941), g(0.914))
    static let sidebarSelect = dyn(g(0.45), g(0.42))
    static let areaBackground = dyn(g(0.894), g(0.22))
    static let areaDot = dyn(g(0.71), g(0.412))
    static let areaDotSelect = dyn(g(0.965), g(0.184))
    static let areaSegmentSelect = dyn(g(0.988), g(0.718))
    static let welcomeText = dyn(g(0.322), g(0.749))
    static let blue = Color(red: 0.173, green: 0.573, blue: 0.984)
    static let green = Color(red: 0.157, green: 0.784, blue: 0.251)
    static let red = Color(red: 0.961, green: 0.176, blue: 0.176)
    static let targetFill = NSColor(srgbRed: 0, green: 0.678, blue: 1, alpha: 0.15)
    static let targetOutline = NSColor(srgbRed: 0.173, green: 0.573, blue: 0.98, alpha: 0.75)
}
