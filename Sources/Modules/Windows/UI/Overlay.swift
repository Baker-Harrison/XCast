import AppKit

final class OverlayWindow: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = true
        level = .statusBar; collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]; isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
}

struct ActivationOverlayRect: Equatable { let rect: CGRect; let active: Bool }

final class SnapOverlayView: NSView {
    var store: Store?
    var activationRects: [ActivationOverlayRect] = [] { didSet { if activationRects != oldValue { needsDisplay = true } } }
    var targetRect: CGRect? { didSet { if targetRect != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        guard let st = store else { return }
        let base: NSColor = st.activationAreaAppearance == .custom ? .controlAccentColor : .labelColor
        for item in activationRects {
            let p = NSBezierPath(roundedRect: item.rect, xRadius: 6, yRadius: 6)
            base.withAlphaComponent(item.active ? 0.35 : 0.12).setFill(); p.fill()
            if st.activationAreaOutline > 0 {
                base.withAlphaComponent(item.active ? 0.9 : 0.4).setStroke(); p.lineWidth = CGFloat(st.activationAreaOutline); p.stroke()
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
        let light = (NSColor.white.withAlphaComponent(0.35), NSColor.white.withAlphaComponent(0.8))
        let dark = (NSColor.black.withAlphaComponent(0.35), NSColor.black.withAlphaComponent(0.7))
        switch a {
        case .light: return light
        case .dark: return dark
        case .inverse: return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? light : dark
        case .custom: return (NSColor.controlAccentColor.withAlphaComponent(0.3), NSColor.controlAccentColor)
        case .automatic: return (Theme.targetFill, Theme.targetOutline)
        }
    }
}

@MainActor
final class OverlayController {
    private let store: Store
    private var windows: [NSScreen: (OverlayWindow, SnapOverlayView)] = [:]

    private let level: NSWindow.Level

    init(store: Store, level: NSWindow.Level = .statusBar) {
        self.store = store
        self.level = level
    }

    func show(activation: [NSScreen: [(CGRect, Bool)]], target: (NSScreen, CGRect)?) {
        var activeScreens = Set<NSScreen>()
        for s in NSScreen.screens {
            let rects = (activation[s] ?? []).map { ActivationOverlayRect(rect: $0.0.offsetBy(dx: -s.frame.minX, dy: -s.frame.minY), active: $0.1) }
            let targetRect = target?.0 == s ? target?.1.offsetBy(dx: -s.frame.minX, dy: -s.frame.minY) : nil
            guard !rects.isEmpty || targetRect != nil else { continue }
            activeScreens.insert(s)
            let (w, v) = windows[s] ?? make(s)
            v.activationRects = rects; v.targetRect = targetRect
            if !w.isVisible { w.orderFrontRegardless() }
        }
        for (screen, (w, v)) in windows where !activeScreens.contains(screen) { v.activationRects = []; v.targetRect = nil; w.orderOut(nil) }
    }

    private func make(_ s: NSScreen) -> (OverlayWindow, SnapOverlayView) {
        let w = OverlayWindow(frame: s.frame), v = SnapOverlayView(frame: CGRect(origin: .zero, size: s.frame.size))
        w.level = level
        v.store = store; w.contentView = v; windows[s] = (w, v); return (w, v)
    }

    func hide() { for (_, (w, _)) in windows { w.orderOut(nil) }; windows.removeAll() }
}
