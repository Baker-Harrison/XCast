import AppKit

/// Click-through, borderless window used for the snap preview and activation-area highlights.
final class OverlayWindow: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
}

/// Draws the faint activation rectangles on one screen plus the target-area preview.
final class SnapOverlayView: NSView {
    var activationRects: [(rect: CGRect, active: Bool)] = [] { didSet { needsDisplay = true } }
    var targetRect: CGRect? { didSet { needsDisplay = true } }
    var darkBackdrop = false

    override func draw(_ dirtyRect: NSRect) {
        let st = Store.shared
        let accent = NSColor.controlAccentColor
        for (r, active) in activationRects {
            let p = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            let base: NSColor = st.activationAreaAppearance == .custom ? accent : NSColor.labelColor
            base.withAlphaComponent(active ? 0.35 : 0.12).setFill(); p.fill()
            if st.activationAreaOutline > 0 {
                base.withAlphaComponent(active ? 0.9 : 0.4).setStroke()
                p.lineWidth = CGFloat(st.activationAreaOutline); p.stroke()
            }
        }
        if let t = targetRect {
            let p = NSBezierPath(roundedRect: t, xRadius: 10, yRadius: 10)
            let (fill, stroke) = Self.targetColors(st.targetAreaAppearance)
            fill.setFill(); p.fill()
            if st.targetAreaOutline > 0 { stroke.setStroke(); p.lineWidth = CGFloat(st.targetAreaOutline) * 2; p.stroke() }
        }
    }

    static func targetColors(_ a: TargetAppearance) -> (NSColor, NSColor) {
        switch a {
        case .light: return (NSColor.white.withAlphaComponent(0.35), NSColor.white.withAlphaComponent(0.8))
        case .dark: return (NSColor.black.withAlphaComponent(0.35), NSColor.black.withAlphaComponent(0.7))
        case .inverse:
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? (NSColor.white.withAlphaComponent(0.35), NSColor.white.withAlphaComponent(0.8))
                        : (NSColor.black.withAlphaComponent(0.35), NSColor.black.withAlphaComponent(0.7))
        case .custom: return (NSColor.controlAccentColor.withAlphaComponent(0.3), NSColor.controlAccentColor)
        case .automatic: return (Theme.targetFill, Theme.targetOutline)
        }
    }
}

@MainActor
final class OverlayController {
    private var windows: [NSScreen: (OverlayWindow, SnapOverlayView)] = [:]

    func show(activation: [NSScreen: [(CGRect, Bool)]], target: (NSScreen, CGRect)?) {
        for s in NSScreen.screens {
            let (w, v) = windows[s] ?? make(s)
            v.activationRects = (activation[s] ?? []).map { (r, a) in (r.offsetBy(dx: -s.frame.minX, dy: -s.frame.minY), a) }
            if let (ts, tr) = target, ts == s { v.targetRect = tr.offsetBy(dx: -s.frame.minX, dy: -s.frame.minY) } else { v.targetRect = nil }
            w.orderFrontRegardless()
        }
    }

    private func make(_ s: NSScreen) -> (OverlayWindow, SnapOverlayView) {
        let w = OverlayWindow(frame: s.frame)
        let v = SnapOverlayView(frame: CGRect(origin: .zero, size: s.frame.size))
        w.contentView = v
        windows[s] = (w, v)
        return (w, v)
    }

    func hide() { for (_, (w, _)) in windows { w.orderOut(nil) }; windows.removeAll() }
}
