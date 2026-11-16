import AppKit

/// Metrics for one layout pass, derived from style + size + screen.
struct LayoutMetrics {
    var style: SwitcherStyle
    var thumbHeight: CGFloat = 0
    var iconSize: CGFloat = 0
    var titleHeight: CGFloat = 18
    var fontSize: CGFloat = 13
    var padding: CGFloat = 8
    var spacing: CGFloat = 6
    var rowWidth: CGFloat = 0 // titles style

    static func make(style: SwitcherStyle, size: SwitcherSize, screen: NSRect) -> LayoutMetrics {
        var m = LayoutMetrics(style: style)
        let idx = CGFloat(size == .auto ? 1 : size.rawValue) // 0 small, 1 medium, 2 large
        switch style {
        case .thumbnails:
            m.thumbHeight = screen.height * [0.11, 0.15, 0.21][Int(idx)]
            m.iconSize = [16, 20, 24][Int(idx)]
            m.fontSize = [11, 13, 14][Int(idx)]
            m.titleHeight = max(m.iconSize, m.fontSize + 6)
        case .appIcons:
            m.iconSize = [56, 88, 128][Int(idx)]
            m.fontSize = [11, 12, 13][Int(idx)]
            m.titleHeight = m.fontSize + 6
        case .titles:
            m.iconSize = [18, 22, 30][Int(idx)]
            m.fontSize = [12, 13, 15][Int(idx)]
            m.titleHeight = m.iconSize + 8
            m.rowWidth = min(screen.width * 0.5, [460, 560, 700][Int(idx)])
        }
        return m
    }

    @MainActor
    func itemSize(for w: Window, showTitles: Bool) -> NSSize {
        switch style {
        case .thumbnails:
            var aspect: CGFloat = 1.5
            if w.frame.height > 0 && w.frame.width > 0 && !w.isWindowless { aspect = w.frame.width / w.frame.height }
            let thumbW = min(max(thumbHeight * aspect, thumbHeight * 0.75), thumbHeight * 2.0)
            return NSSize(width: thumbW + padding * 2, height: thumbHeight + titleHeight + spacing + padding * 2)
        case .appIcons:
            let w = iconSize + padding * 2 + 8
            return NSSize(width: w, height: iconSize + padding * 2 + (showTitles ? titleHeight + 2 : 0))
        case .titles:
            return NSSize(width: rowWidth, height: titleHeight)
        }
    }
}

/// Pre-rendered bitmaps for icons and SF Symbols, so item views show them as layer contents
/// instead of re-rasterizing an NSImage into a backing store every time the switcher opens.
@MainActor
enum ImageCache {
    private static var symbols: [String: CGImage] = [:]

    /// A tinted symbol at `pointSize`, rendered for `scale`. Returns the image and its size in points.
    static func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight, color: NSColor, scale: CGFloat) -> (CGImage, NSSize)? {
        let key = "\(name)|\(pointSize)|\(weight.rawValue)|\(color.hash)|\(scale)"
        if let img = symbols[key] { return (img, NSSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)) }
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) else { return nil }
        let size = base.size
        let tinted = NSImage(size: size, flipped: false) { r in
            base.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        var rect = NSRect(origin: .zero, size: NSSize(width: size.width * scale, height: size.height * scale))
        guard let cg = tinted.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        symbols[key] = cg
        return (cg, size)
    }

    /// The app's icon rendered at `points` × `scale` (a few sizes are cached per app).
    static func icon(for app: Application, points: CGFloat, scale: CGFloat) -> CGImage? {
        let px = Int((points * scale).rounded(.up))
        if let img = app.iconCache[px] { return img }
        var rect = NSRect(x: 0, y: 0, width: px, height: px)
        guard let cg = app.icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        if app.iconCache.count >= 3 { app.iconCache.removeAll() }
        app.iconCache[px] = cg
        return cg
    }
}

/// A view that shows a CGImage as its layer contents (no drawing, no backing store of its own).
final class LayerImageView: NSView {
    init(frame: NSRect, image: CGImage?, gravity: CALayerContentsGravity = .resizeAspect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = gravity
        layer?.contents = image
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
}

final class ItemView: NSView {
    let item: Window
    var index = 0
    var onClick: ((Int) -> Void)?
    var onAction: ((Int, WindowAction) -> Void)?

    var isSelected = false { didSet { if oldValue != isSelected { needsDisplay = true; updateTitleVisibility() } } }
    var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true; updateHoverControls() } } }

    private let metrics: LayoutMetrics
    private let prefs: Settings
    private let scale: CGFloat
    private let thumbLayer = CALayer()
    private let titleField = NSTextField(labelWithString: "")
    private var placeholder: NSView?
    private var controls: [CircleButton] = []
    private var hoverOrigin: NSPoint?

    enum WindowAction { case close, minimize, fullscreen, quit }

    init(window: Window, metrics: LayoutMetrics, prefs: Settings, size: NSSize, scale: CGFloat) {
        self.item = window
        self.metrics = metrics
        self.prefs = prefs
        self.scale = scale
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = 10
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func iconView(_ frame: NSRect) -> LayerImageView {
        LayerImageView(frame: frame, image: ImageCache.icon(for: item.app, points: max(frame.width, frame.height), scale: scale))
    }

    private func build() {
        let m = metrics
        let b = bounds
        titleField.font = .systemFont(ofSize: m.fontSize, weight: metrics.style == .titles ? .regular : .medium)
        titleField.lineBreakMode = prefs.titleTruncation.lineBreak
        titleField.maximumNumberOfLines = 1
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.stringValue = item.displayTitle(prefs.titleContent)
        titleField.textColor = .labelColor

        switch m.style {
        case .thumbnails:
            let iconFrame = NSRect(x: m.padding, y: m.padding, width: m.iconSize, height: m.iconSize)
            addSubview(iconView(iconFrame))
            let titleX = iconFrame.maxX + 5
            titleField.frame = NSRect(x: titleX, y: m.padding + (m.titleHeight - m.fontSize - 4) / 2, width: b.width - titleX - m.padding, height: m.fontSize + 4)
            addSubview(titleField)
            let thumbFrame = NSRect(x: m.padding, y: m.padding + m.titleHeight + m.spacing, width: b.width - m.padding * 2, height: m.thumbHeight)
            thumbLayer.frame = thumbFrame
            thumbLayer.contentsGravity = .resizeAspect
            thumbLayer.cornerRadius = 4
            thumbLayer.masksToBounds = true
            layer?.addSublayer(thumbLayer)
            if item.isWindowless || item.thumbnail == nil {
                let big = iconView(thumbFrame.insetBy(dx: thumbFrame.width * 0.3, dy: thumbFrame.height * 0.22))
                big.alphaValue = item.isWindowless ? 0.5 : 0.8
                addSubview(big)
                placeholder = big
                if item.isWindowless {
                    let noWindowField = NSTextField(labelWithString: "No Window")
                    noWindowField.font = .systemFont(ofSize: m.fontSize)
                    noWindowField.textColor = .secondaryLabelColor
                    noWindowField.sizeToFit()
                    noWindowField.frame.origin = NSPoint(x: thumbFrame.midX - noWindowField.frame.width / 2, y: thumbFrame.maxY - noWindowField.frame.height - 4)
                    addSubview(noWindowField)
                }
            }
            setThumbnail(item.thumbnail)
            addStatusIcons(anchor: NSPoint(x: thumbFrame.maxX - 4, y: thumbFrame.minY + 4))
            addBadge(near: iconFrame)
            hoverOrigin = NSPoint(x: thumbFrame.minX + 6, y: thumbFrame.minY + 6)
        case .appIcons:
            let iconFrame = NSRect(x: (b.width - m.iconSize) / 2, y: m.padding, width: m.iconSize, height: m.iconSize)
            let icon = iconView(iconFrame)
            if item.isWindowless { icon.alphaValue = 0.55 }
            addSubview(icon)
            titleField.alignment = .center
            titleField.frame = NSRect(x: 4, y: iconFrame.maxY + 4, width: b.width - 8, height: m.fontSize + 4)
            titleField.font = .systemFont(ofSize: m.fontSize)
            addSubview(titleField)
            updateTitleVisibility()
            addStatusIcons(anchor: NSPoint(x: b.width - 4, y: 4))
            addBadge(near: iconFrame)
            hoverOrigin = NSPoint(x: 6, y: 6)
        case .titles:
            let iconFrame = NSRect(x: m.padding, y: (b.height - m.iconSize) / 2, width: m.iconSize, height: m.iconSize)
            addSubview(iconView(iconFrame))
            let x = iconFrame.maxX + 8
            titleField.frame = NSRect(x: x, y: (b.height - m.fontSize - 5) / 2, width: b.width - x - 90, height: m.fontSize + 5)
            if item.isWindowless { titleField.textColor = .secondaryLabelColor }
            addSubview(titleField)
            addStatusIcons(anchor: NSPoint(x: b.width - m.padding, y: (b.height - 14) / 2))
            addBadge(near: iconFrame)
        }
        if prefs.hideColoredCircles || item.isWindowless { hoverOrigin = nil }
    }

    func setThumbnail(_ image: CGImage?) {
        guard metrics.style == .thumbnails else { return }
        thumbLayer.contents = image
        if image != nil {
            placeholder?.removeFromSuperview()
            placeholder = nil
        }
    }

    private func updateTitleVisibility() {
        guard metrics.style == .appIcons else { return }
        titleField.isHidden = !(prefs.appIconsShowTitles || isSelected)
    }

    /// Status pill (minimized / hidden / fullscreen / Space), laid out by hand: no stack view or
    /// constraints, which would pull the whole panel into Auto Layout on every rebuild.
    private func addStatusIcons(anchor: NSPoint) {
        var symbols: [(String?, String)] = []
        if !prefs.hideStatusIcons {
            if item.isMinimized { symbols.append(("minus.circle.fill", "Window is minimized")) }
            if item.app.isHidden { symbols.append(("eye.slash.fill", "App is hidden")) }
            if item.isFullscreen { symbols.append(("arrow.up.left.and.arrow.down.right.circle.fill", "Window is fullscreen")) }
            if item.isWindowless && metrics.style != .thumbnails { symbols.append(("circle.dashed", "App is running but has no open window")) }
        }
        if !prefs.hideSpaceLabels && !Spaces.isSingleSpace && !item.isWindowless {
            if item.isOnAllSpaces {
                symbols.append(("square.stack.3d.up.fill", "Window is on every Space"))
            } else if let n = item.spaceNumber {
                symbols.append((nil, "\(n)"))
            }
        }
        guard !symbols.isEmpty else { return }
        var views: [NSView] = []
        for (symbol, text) in symbols {
            if let symbol, let (img, size) = ImageCache.symbol(symbol, pointSize: 12, weight: .semibold, color: .white, scale: scale) {
                let v = LayerImageView(frame: NSRect(origin: .zero, size: size), image: img)
                v.toolTip = text
                views.append(v)
            } else if symbol == nil {
                let label = NSTextField(labelWithString: text)
                label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
                label.textColor = .white
                label.alignment = .center
                label.toolTip = String(format: "Window is on Space %@", text)
                label.sizeToFit()
                label.frame.size.width = max(14, label.frame.width)
                views.append(label)
            }
        }
        guard !views.isEmpty else { return }
        let insetX: CGFloat = 5, insetY: CGFloat = 2, gap: CGFloat = 3
        let contentH = views.map(\.frame.height).max() ?? 12
        let height = max(16, contentH + insetY * 2)
        let width = views.map(\.frame.width).reduce(0, +) + gap * CGFloat(views.count - 1) + insetX * 2
        let pill = NSView(frame: NSRect(x: anchor.x - width, y: anchor.y, width: width, height: height))
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        pill.layer?.cornerRadius = 8
        var x = insetX
        for v in views {
            v.frame.origin = NSPoint(x: x, y: (height - v.frame.height) / 2)
            x += v.frame.width + gap
            pill.addSubview(v)
        }
        addSubview(pill)
    }

    private func addBadge(near iconFrame: NSRect) {
        guard !prefs.hideAppBadges, let badge = item.app.badge, !badge.isEmpty else { return }
        let badgeField = NSTextField(labelWithString: badge.count > 3 ? "•" : badge)
        badgeField.font = .systemFont(ofSize: max(9, iconFrame.width * 0.22), weight: .semibold)
        badgeField.textColor = .white
        badgeField.alignment = .center
        badgeField.drawsBackground = false
        badgeField.sizeToFit()
        let h = max(badgeField.frame.height, iconFrame.width * 0.3)
        let w = max(h, badgeField.frame.width + 6)
        let container = NSView(frame: NSRect(x: iconFrame.maxX - w * 0.7, y: iconFrame.minY - h * 0.25, width: w, height: h))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.systemRed.cgColor
        container.layer?.cornerRadius = h / 2
        badgeField.frame = NSRect(x: 0, y: (h - badgeField.frame.height) / 2, width: w, height: badgeField.frame.height)
        container.addSubview(badgeField)
        addSubview(container)
    }

    /// The close / minimize / fullscreen circles are only created the first time the item is hovered.
    private func addHoverControls(origin: NSPoint) {
        let specs: [(NSColor, String, WindowAction, String)] = [
            (.systemRed, "xmark", .close, "Close window"),
            (.systemYellow, "minus", .minimize, "Minimize/Deminimize window"),
            (.systemGreen, "arrow.up.left.and.arrow.down.right", .fullscreen, "Fullscreen/Defullscreen window"),
        ]
        let d: CGFloat = 14
        for (i, (color, symbol, action, tip)) in specs.enumerated() {
            let b = CircleButton(color: color, symbol: symbol, diameter: d)
            b.frame = NSRect(x: origin.x + CGFloat(i) * (d + 6), y: origin.y, width: d, height: d)
            b.toolTip = tip
            b.onPress = { [weak self] in
                guard let self else { return }
                self.onAction?(self.index, action)
            }
            addSubview(b)
            controls.append(b)
        }
    }

    private func updateHoverControls() {
        if isHovered, controls.isEmpty, let origin = hoverOrigin { addHoverControls(origin: origin) }
        controls.forEach { $0.isHidden = !isHovered }
    }

    // Selection/hover highlight is drawn by the layer itself (no bitmap backing store per item).
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        if isSelected {
            layer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
            layer.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
            layer.borderWidth = 2
        } else {
            layer.backgroundColor = isHovered ? NSColor.labelColor.withAlphaComponent(0.08).cgColor : nil
            layer.borderWidth = 0
        }
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?(index) }
    }
}

final class CircleButton: NSView {
    let color: NSColor
    let symbol: String
    var onPress: (() -> Void)?
    private var hovering = false

    init(color: NSColor, symbol: String, diameter: CGFloat) {
        self.color = color
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)).fill()
        NSColor.black.withAlphaComponent(0.25).setStroke()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        if hovering, let (img, s) = ImageCache.symbol(symbol, pointSize: bounds.width * 0.55, weight: .bold,
                                                      color: NSColor.black.withAlphaComponent(0.6), scale: window?.backingScaleFactor ?? 2) {
            NSGraphicsContext.current?.cgContext.draw(img, in: NSRect(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2, width: s.width, height: s.height))
        }
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onPress?() }
}
