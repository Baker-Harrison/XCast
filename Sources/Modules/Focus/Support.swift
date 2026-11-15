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

/// ~/Library/Application Support/XCast/Focus Timer, filled once from the standalone app's folder.
enum FocusStorage {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("XCast", isDirectory: true)
            .appendingPathComponent("Focus Timer", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let legacy = base.appendingPathComponent("Tomato2", isDirectory: true).appendingPathComponent("sessions.json")
        let target = url.appendingPathComponent("sessions.json")
        if !FileManager.default.fileExists(atPath: target.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: target)
        }
        return url
    }()

    static var sessionsURL: URL { directory.appendingPathComponent("sessions.json") }
}

extension HotkeyPreset {
    var combo: HotKeyCombo? {
        let key = UInt32(kVK_ANSI_T)
        switch self {
        case .controlOptionT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(controlKey | optionKey))
        case .commandShiftT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(cmdKey | shiftKey))
        case .controlCommandT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(controlKey | cmdKey))
        case .optionShiftT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(optionKey | shiftKey))
        case .none: return nil
        }
    }
}

/// The menu bar clock face: a template image normally, a filled disk once a session runs over.
@MainActor
enum MenuBarArtwork {
    private static let normal = render(overtime: false)
    private static let late = render(overtime: true)

    static func image(overtime: Bool) -> NSImage { overtime ? late : normal }

    private static func render(overtime: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let ink = NSColor.black
            ink.setStroke()
            ink.setFill()
            let center = NSPoint(x: 9, y: 9)
            let radius: CGFloat = 7.2
            if overtime {
                let disk = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 14, height: 14))
                disk.fill()
                NSColor.white.setStroke()
                let hand = NSBezierPath()
                hand.lineWidth = 1.4
                hand.lineCapStyle = .round
                hand.move(to: center)
                hand.line(to: NSPoint(x: center.x + 4.2, y: center.y + 2.4))
                hand.stroke()
                return true
            }
            for index in 0..<12 {
                let angle = CGFloat(index) / 12 * .pi * 2 - .pi / 2
                let inner = radius - 2.1
                let tick = NSBezierPath()
                tick.lineWidth = 1
                tick.lineCapStyle = .round
                tick.move(to: NSPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                tick.line(to: NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
                tick.stroke()
            }
            let hand = NSBezierPath()
            hand.lineWidth = 1.6
            hand.lineCapStyle = .round
            hand.move(to: center)
            let angle = -CGFloat.pi / 6
            hand.line(to: NSPoint(x: center.x + cos(angle) * 5.2, y: center.y + sin(angle) * 5.2))
            hand.stroke()
            NSBezierPath(ovalIn: NSRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6)).fill()
            return true
        }
        image.isTemplate = !overtime
        return image
    }

    /// Three bars for the menu button in the timer window's title bar.
    static func headerMenuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 14), flipped: false) { _ in
            NSColor(white: 0.153, alpha: 1).setFill()
            for index in 0..<3 {
                NSRect(x: 0, y: CGFloat(index) * 6, width: 20, height: 2).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The timer window. Handles the standalone app's menu shortcuts (⌘T, ⌘B, ⌘P…) while it is key.
final class FocusWindow: NSWindow {
    var keyHandler: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyHandler?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
