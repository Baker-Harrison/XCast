import AppKit

struct LayoutMetrics {
    var style: SwitcherStyle
    var thumbHeight: CGFloat = 0, iconSize: CGFloat = 0, titleHeight: CGFloat = 18
    var fontSize: CGFloat = 13, padding: CGFloat = 8, spacing: CGFloat = 6, rowWidth: CGFloat = 0

    static func make(style: SwitcherStyle, size: SwitcherSize, screen: NSRect) -> LayoutMetrics {
        var m = LayoutMetrics(style: style)
        let idx = size == .auto ? 1 : size.rawValue
        switch style {
        case .thumbnails:
            m.thumbHeight = screen.height * [0.11, 0.15, 0.21][idx]; m.iconSize = [16, 20, 24][idx]
            m.fontSize = [11, 13, 14][idx]; m.titleHeight = max(m.iconSize, m.fontSize + 6)
        case .appIcons:
            m.iconSize = [56, 88, 128][idx]; m.fontSize = [11, 12, 13][idx]; m.titleHeight = m.fontSize + 6
        case .titles:
            m.iconSize = [18, 22, 30][idx]; m.fontSize = [12, 13, 15][idx]
            m.titleHeight = m.iconSize + 8; m.rowWidth = min(screen.width * 0.5, [460, 560, 700][idx])
        }
        return m
    }

    @MainActor
    func itemSize(for w: Window, showTitles: Bool) -> NSSize {
        switch style {
        case .thumbnails:
            let aspect: CGFloat = w.frame.height > 0 && w.frame.width > 0 && !w.isWindowless ? w.frame.width / w.frame.height : 1.5
            let thumbW = min(max(thumbHeight * aspect, thumbHeight * 0.75), thumbHeight * 2.0)
            return NSSize(width: thumbW + padding * 2, height: thumbHeight + titleHeight + spacing + padding * 2)
        case .appIcons:
            return NSSize(width: iconSize + padding * 2 + 8, height: iconSize + padding * 2 + (showTitles ? titleHeight + 2 : 0))
        case .titles:
            return NSSize(width: rowWidth, height: titleHeight)
        }
    }
}

@MainActor
enum ImageCache {
    private static var symbolCache: [String: CGImage] = [:]
    static func purge() { symbolCache.removeAll() }

    static func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight, color: NSColor, scale: CGFloat) -> (CGImage, NSSize)? {
        let key = "\(name)|\(pointSize)|\(weight.rawValue)|\(color.hash)|\(scale)"
        if let img = symbolCache[key] { return (img, NSSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)) }
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) else { return nil }
        let size = base.size
        let tinted = NSImage(size: size, flipped: false) { r in base.draw(in: r); color.set(); r.fill(using: .sourceAtop); return true }
        var rect = NSRect(origin: .zero, size: NSSize(width: size.width * scale, height: size.height * scale))
        guard let cg = tinted.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        if symbolCache.count >= 64 { symbolCache.removeAll() }
        symbolCache[key] = cg
        return (cg, size)
    }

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

final class ItemView: NSView {
    let item: Window
    var index = 0
    var onClick: ((Int) -> Void)?
    var onAction: ((Int, WindowAction) -> Void)?
    var isSelected = false { didSet { if oldValue != isSelected { needsDisplay = true; updateTitleVisibility() } } }
    var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true; updateHoverControls() } } }

    private let metrics: LayoutMetrics, prefs: SwitcherSettings, scale: CGFloat
    private let thumbLayer = CALayer(), titleField = NSTextField(labelWithString: "")
    private var placeholder: NSView?, controls: [NSButton] = [], hoverOrigin: NSPoint?

    enum WindowAction: Int { case close, minimize, fullscreen, quit }

    init(window: Window, metrics: LayoutMetrics, prefs: SwitcherSettings, size: NSSize, scale: CGFloat) {
        self.item = window; self.metrics = metrics; self.prefs = prefs; self.scale = scale
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = 10; layer?.cornerCurve = .continuous
        build()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    private func layerView(_ frame: NSRect, image: CGImage?) -> NSView {
        let v = NSView(frame: frame); v.wantsLayer = true
        v.layer?.contentsGravity = .resizeAspect; v.layer?.contents = image
        return v
    }

    private func iconView(_ frame: NSRect) -> NSView {
        layerView(frame, image: ImageCache.icon(for: item.app, points: max(frame.width, frame.height), scale: scale))
    }

    private func build() {
        let m = metrics, b = bounds
        titleField.font = .systemFont(ofSize: m.fontSize, weight: m.style == .thumbnails ? .medium : .regular)
        titleField.lineBreakMode = prefs.titleTruncation.lineBreak
        titleField.maximumNumberOfLines = 1; titleField.cell?.truncatesLastVisibleLine = true
        titleField.stringValue = item.displayTitle(prefs.titleContent)
        titleField.textColor = (m.style == .titles && item.isWindowless) ? .secondaryLabelColor : .labelColor

        let iconFrame: NSRect, statusAnchor: NSPoint
        switch m.style {
        case .thumbnails:
            iconFrame = NSRect(x: m.padding, y: m.padding, width: m.iconSize, height: m.iconSize)
            let titleX = iconFrame.maxX + 5
            titleField.frame = NSRect(x: titleX, y: m.padding + (m.titleHeight - m.fontSize - 4) / 2, width: b.width - titleX - m.padding, height: m.fontSize + 4)
            let tf = NSRect(x: m.padding, y: m.padding + m.titleHeight + m.spacing, width: b.width - m.padding * 2, height: m.thumbHeight)
            thumbLayer.frame = tf; thumbLayer.contentsGravity = .resizeAspect
            thumbLayer.cornerRadius = 7; thumbLayer.cornerCurve = .continuous; thumbLayer.masksToBounds = true
            layer?.addSublayer(thumbLayer)
            if item.isWindowless || item.thumbnail == nil {
                let big = iconView(tf.insetBy(dx: tf.width * 0.3, dy: tf.height * 0.22))
                big.alphaValue = item.isWindowless ? 0.5 : 0.8
                addSubview(big); placeholder = big
                if item.isWindowless {
                    let lbl = NSTextField(labelWithString: "No Window")
                    lbl.font = .systemFont(ofSize: m.fontSize); lbl.textColor = .secondaryLabelColor; lbl.sizeToFit()
                    lbl.frame.origin = NSPoint(x: tf.midX - lbl.frame.width / 2, y: tf.maxY - lbl.frame.height - 4)
                    addSubview(lbl)
                }
            }
            setThumbnail(item.thumbnail)
            statusAnchor = NSPoint(x: tf.maxX - 4, y: tf.minY + 4); hoverOrigin = NSPoint(x: tf.minX + 6, y: tf.minY + 6)
        case .appIcons:
            iconFrame = NSRect(x: (b.width - m.iconSize) / 2, y: m.padding, width: m.iconSize, height: m.iconSize)
            titleField.alignment = .center
            titleField.frame = NSRect(x: 4, y: iconFrame.maxY + 4, width: b.width - 8, height: m.fontSize + 4)
            statusAnchor = NSPoint(x: b.width - 4, y: 4); hoverOrigin = NSPoint(x: 6, y: 6)
        case .titles:
            iconFrame = NSRect(x: m.padding, y: (b.height - m.iconSize) / 2, width: m.iconSize, height: m.iconSize)
            let x = iconFrame.maxX + 8
            titleField.frame = NSRect(x: x, y: (b.height - m.fontSize - 5) / 2, width: b.width - x - 90, height: m.fontSize + 5)
            statusAnchor = NSPoint(x: b.width - m.padding, y: (b.height - 14) / 2)
        }
        let icon = iconView(iconFrame)
        if m.style == .appIcons && item.isWindowless { icon.alphaValue = 0.55 }
        addSubview(icon); addSubview(titleField); updateTitleVisibility()
        addStatusIcons(anchor: statusAnchor); addBadge(near: iconFrame)
        if prefs.hideColoredCircles || item.isWindowless { hoverOrigin = nil }
    }

    func setThumbnail(_ image: CGImage?) {
        guard metrics.style == .thumbnails else { return }
        thumbLayer.contents = image
        if image != nil { placeholder?.removeFromSuperview(); placeholder = nil }
    }

    private func updateTitleVisibility() { if metrics.style == .appIcons { titleField.isHidden = !(prefs.appIconsShowTitles || isSelected) } }

    private func addStatusIcons(anchor: NSPoint) {
        var symbols: [(String?, String)] = []
        if !prefs.hideStatusIcons {
            if item.isMinimized { symbols.append(("minus.circle.fill", "Window is minimized")) }
            if item.app.isHidden { symbols.append(("eye.slash.fill", "App is hidden")) }
            if item.isFullscreen { symbols.append(("arrow.up.left.and.arrow.down.right.circle.fill", "Window is fullscreen")) }
            if item.isWindowless && metrics.style != .thumbnails { symbols.append(("circle.dashed", "App is running but has no open window")) }
        }
        if !prefs.hideSpaceLabels && !item.app.spaces.isSingleSpace && !item.isWindowless {
            if item.isOnAllSpaces { symbols.append(("square.stack.3d.up.fill", "Window is on every Space")) }
            else if let n = item.spaceNumber { symbols.append((nil, "\(n)")) }
        }
        let views: [NSView] = symbols.compactMap { symbol, text in
            if let symbol {
                guard let (img, size) = ImageCache.symbol(symbol, pointSize: 12, weight: .semibold, color: .white, scale: scale) else { return nil }
                let v = layerView(NSRect(origin: .zero, size: size), image: img); v.toolTip = text; return v
            }
            let l = NSTextField(labelWithString: text)
            l.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold); l.textColor = .white; l.alignment = .center
            l.toolTip = "Window is on Space \(text)"; l.sizeToFit(); l.frame.size.width = max(14, l.frame.width)
            return l
        }
        guard !views.isEmpty else { return }
        let insetX: CGFloat = 5, gap: CGFloat = 3
        let h = max(16, (views.map(\.frame.height).max() ?? 12) + 4)
        let w = views.map(\.frame.width).reduce(0, +) + gap * CGFloat(views.count - 1) + insetX * 2
        let pill = NSView(frame: NSRect(x: anchor.x - w, y: anchor.y, width: w, height: h))
        pill.wantsLayer = true; pill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor; pill.layer?.cornerRadius = 8
        var x = insetX
        for v in views { v.frame.origin = NSPoint(x: x, y: (h - v.frame.height) / 2); x += v.frame.width + gap; pill.addSubview(v) }
        addSubview(pill)
    }

    private func addBadge(near iconFrame: NSRect) {
        guard !prefs.hideAppBadges, let badge = item.app.badge, !badge.isEmpty else { return }
        let f = NSTextField(labelWithString: badge.count > 3 ? "•" : badge)
        f.font = .systemFont(ofSize: max(9, iconFrame.width * 0.22), weight: .semibold)
        f.textColor = .white; f.alignment = .center; f.drawsBackground = false; f.sizeToFit()
        let h = max(f.frame.height, iconFrame.width * 0.3), w = max(h, f.frame.width + 6)
        let box = NSView(frame: NSRect(x: iconFrame.maxX - w * 0.7, y: iconFrame.minY - h * 0.25, width: w, height: h))
        box.wantsLayer = true; box.layer?.backgroundColor = NSColor.systemRed.cgColor; box.layer?.cornerRadius = h / 2
        f.frame = NSRect(x: 0, y: (h - f.frame.height) / 2, width: w, height: f.frame.height)
        box.addSubview(f); addSubview(box)
    }

    private func updateHoverControls() {
        if isHovered, controls.isEmpty, let origin = hoverOrigin {
            let specs: [(NSColor, String, WindowAction, String)] = [
                (.systemRed, "xmark.circle.fill", .close, "Close window"),
                (.systemYellow, "minus.circle.fill", .minimize, "Minimize/Deminimize window"),
                (.systemGreen, "plus.circle.fill", .fullscreen, "Fullscreen/Defullscreen window"),
            ]
            for (i, (color, symbol, action, tip)) in specs.enumerated() {
                let b = NSButton(frame: NSRect(x: origin.x + CGFloat(i) * 20, y: origin.y, width: 15, height: 15))
                b.isBordered = false; b.title = ""; b.toolTip = tip; b.tag = action.rawValue
                b.target = self; b.action = #selector(controlPressed(_:))
                let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .bold).applying(.init(paletteColors: [NSColor.black.withAlphaComponent(0.65), color]))
                b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?.withSymbolConfiguration(cfg)
                addSubview(b); controls.append(b)
            }
        }
        controls.forEach { $0.isHidden = !isHovered }
    }

    @objc private func controlPressed(_ sender: NSButton) {
        if let action = WindowAction(rawValue: sender.tag) { onAction?(index, action) }
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = isSelected ? NSColor.labelColor.withAlphaComponent(0.13).cgColor : (isHovered ? NSColor.labelColor.withAlphaComponent(0.07).cgColor : nil)
        layer.borderColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor : nil
        layer.borderWidth = isSelected ? 1.5 : 0
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?(index) } }
}
