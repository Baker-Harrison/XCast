import AppKit
import XCastKit

final class FlippedView: NSView { override var isFlipped: Bool { true } }

@MainActor
final class SwitcherPanel: NSPanel {
    private let effect = NSVisualEffectView(), scroll = NSScrollView(), grid = FlippedView()
    private let searchIcon = NSImageView(), searchField = NSTextField(labelWithString: "")
    private let hintField = NSTextField(labelWithString: ""), emptyField = NSTextField(labelWithString: "No open windows")
    private(set) var itemViews: [ItemView] = []
    private var rows: [[Int]] = [], hoveredIndex: Int?, lastMouse: NSPoint?

    var onClick: ((Int) -> Void)?, onHover: ((Int) -> Void)?, onAction: ((Int, ItemView.WindowAction) -> Void)?
    private let preferences: SwitcherPreferences

    init(preferences: SwitcherPreferences) {
        self.preferences = preferences
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true; level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear; isOpaque = false; hasShadow = true; hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true; acceptsMouseMovedEvents = true; isReleasedWhenClosed = false; animationBehavior = .none

        effect.material = .hudWindow; effect.blendingMode = .behindWindow; effect.state = .active; effect.wantsLayer = true
        effect.layer?.cornerRadius = 16; effect.layer?.cornerCurve = .continuous; effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1; effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        contentView = effect

        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay; scroll.documentView = grid
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")?.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        searchIcon.contentTintColor = .secondaryLabelColor
        searchField.font = .systemFont(ofSize: 14.5, weight: .medium); searchField.lineBreakMode = .byTruncatingHead
        hintField.font = .systemFont(ofSize: 11); hintField.textColor = .tertiaryLabelColor; hintField.alignment = .center
        emptyField.font = .systemFont(ofSize: 14); emptyField.textColor = .secondaryLabelColor; emptyField.alignment = .center
        [scroll, searchIcon, searchField, hintField, emptyField].forEach(effect.addSubview)
        effect.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func reload(windows: [Window], selected: Int, screen: NSScreen, search: String?, hint: String?) {
        let prefs = preferences.value
        appearance = prefs.theme == .system ? nil : NSAppearance(named: prefs.theme == .light ? .aqua : .darkAqua)
        itemViews.forEach { $0.removeFromSuperview() }; itemViews = []
        let vf = screen.visibleFrame, maxW = vf.width * CGFloat(prefs.maxWidthPercent) / 100
        let maxH = vf.height * CGFloat(prefs.maxHeightPercent) / 100, outer: CGFloat = 14, gap: CGFloat = 4

        let candidates: [SwitcherSize] = prefs.size == .auto ? [.large, .medium, .small] : [prefs.size]
        var metrics = LayoutMetrics.make(style: prefs.style, size: candidates[0], screen: vf)
        var layout = computeLayout(windows, metrics, maxWidth: maxW - outer * 2, gap: gap, showTitles: prefs.appIconsShowTitles)
        if prefs.size == .auto {
            for c in candidates {
                let m = LayoutMetrics.make(style: prefs.style, size: c, screen: vf)
                let l = computeLayout(windows, m, maxWidth: maxW - outer * 2, gap: gap, showTitles: prefs.appIconsShowTitles)
                metrics = m; layout = l
                if l.height + outer * 2 <= maxH { break }
            }
        }

        rows = layout.rows
        for (i, w) in windows.enumerated() {
            let v = ItemView(window: w, metrics: metrics, prefs: prefs, size: layout.frames[i].size, scale: screen.backingScaleFactor)
            v.frame = layout.frames[i]; v.index = i; v.isSelected = i == selected
            v.onClick = { [weak self] idx in self?.onClick?(idx) }
            v.onAction = { [weak self] idx, a in self?.onAction?(idx, a) }
            grid.addSubview(v); itemViews.append(v)
        }

        let headerH: CGFloat = search != nil ? 30 : 0, footerH: CGFloat = hint != nil ? 18 : 0
        let contentW = max(layout.width, search != nil ? 320 : 0, windows.isEmpty ? 240 : 0)
        let contentH = windows.isEmpty ? 40 : layout.height
        let visibleH = min(contentH, maxH - outer * 2 - headerH - footerH)
        let panelSize = NSSize(width: contentW + outer * 2, height: visibleH + outer * 2 + headerH + footerH)

        grid.frame = NSRect(x: 0, y: 0, width: contentW, height: contentH)
        for row in rows {
            guard let first = row.first, let last = row.last else { continue }
            let dx = (contentW - (itemViews[last].frame.maxX - itemViews[first].frame.minX)) / 2 - itemViews[first].frame.minX
            for i in row { itemViews[i].frame.origin.x += dx }
        }

        searchIcon.isHidden = search == nil; searchField.isHidden = search == nil
        searchField.stringValue = search?.isEmpty == true ? "Filter windows…" : (search ?? "")
        searchField.textColor = search?.isEmpty == true ? .tertiaryLabelColor : .labelColor
        searchIcon.frame = NSRect(x: outer + 4, y: panelSize.height - outer - 22, width: 16, height: 18)
        searchField.frame = NSRect(x: outer + 26, y: panelSize.height - outer - 23, width: panelSize.width - outer * 2 - 30, height: 22)
        hintField.isHidden = hint == nil; hintField.stringValue = hint ?? ""
        hintField.frame = NSRect(x: outer, y: 6, width: panelSize.width - outer * 2, height: 16)
        emptyField.isHidden = !windows.isEmpty
        emptyField.stringValue = search?.isEmpty == false ? "No matching windows" : "No open windows"
        emptyField.frame = NSRect(x: outer, y: outer + footerH + 10, width: panelSize.width - outer * 2, height: 20)
        scroll.frame = NSRect(x: outer, y: outer + footerH, width: contentW, height: visibleH)

        setFrame(NSRect(x: vf.midX - panelSize.width / 2, y: vf.midY - panelSize.height / 2, width: panelSize.width, height: panelSize.height).integral, display: true)
        scrollToSelected(selected)
        hoveredIndex = nil
    }

    private struct Layout { var frames: [NSRect]; var rows: [[Int]]; var width: CGFloat; var height: CGFloat }

    private func computeLayout(_ windows: [Window], _ m: LayoutMetrics, maxWidth: CGFloat, gap: CGFloat, showTitles: Bool) -> Layout {
        var frames: [NSRect] = [], rows: [[Int]] = [[]], x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for (i, w) in windows.enumerated() {
            var size = m.itemSize(for: w, showTitles: showTitles)
            size.width = min(size.width, maxWidth)
            if !rows[rows.count - 1].isEmpty && (m.style == .titles || x + size.width > maxWidth) {
                y += rowH + gap; x = 0; rowH = 0; rows.append([])
            }
            frames.append(NSRect(x: x, y: y, width: size.width, height: size.height))
            rows[rows.count - 1].append(i)
            x += size.width + gap; maxX = max(maxX, x - gap); rowH = max(rowH, size.height)
        }
        return Layout(frames: frames, rows: rows, width: maxX, height: windows.isEmpty ? 0 : y + rowH)
    }

    func select(_ index: Int) { itemViews.forEach { $0.isSelected = $0.index == index }; scrollToSelected(index) }
    func updateThumbnail(for wid: CGWindowID) { for v in itemViews where v.item.windowId == wid { v.setThumbnail(v.item.thumbnail) } }
    private func scrollToSelected(_ index: Int) { if itemViews.indices.contains(index) { grid.scrollToVisible(itemViews[index].frame.insetBy(dx: 0, dy: -6)) } }

    func index(from current: Int, direction: Direction) -> Int {
        guard !itemViews.isEmpty, let r = rows.firstIndex(where: { $0.contains(current) }) else { return 0 }
        let targetRow = direction == .up ? (r == 0 ? rows.count - 1 : r - 1) : (r == rows.count - 1 ? 0 : r + 1)
        let midX = itemViews[current].frame.midX
        return rows[targetRow].min { abs(itemViews[$0].frame.midX - midX) < abs(itemViews[$1].frame.midX - midX) } ?? current
    }

    var isSingleColumn: Bool { rows.allSatisfy { $0.count <= 1 } }
    enum Direction { case up, down }

    override func mouseMoved(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        defer { lastMouse = p }
        guard let last = lastMouse, last != p else { return }
        let idx = itemViews.first { $0.frame.contains(grid.convert(event.locationInWindow, from: nil)) }?.index
        guard idx != hoveredIndex else { return }
        if let h = hoveredIndex, itemViews.indices.contains(h) { itemViews[h].isHovered = false }
        hoveredIndex = idx
        if let idx { itemViews[idx].isHovered = true; onHover?(idx) }
    }

    override func mouseExited(with event: NSEvent) {
        if let h = hoveredIndex, itemViews.indices.contains(h) { itemViews[h].isHovered = false }
        hoveredIndex = nil
    }

    func resetMouseTracking() { lastMouse = NSEvent.mouseLocation }
    func clearItems() { itemViews.forEach { $0.removeFromSuperview() }; itemViews = []; rows = []; hoveredIndex = nil }
}

@MainActor
final class PreviewPanel {
    private let panel: NSPanel
    private let imageLayer = CALayer()
    private var windowId: CGWindowID?, hasLiveFrame = false, fadeIn = true

    init() {
        let content = NSView(); content.wantsLayer = true
        imageLayer.contentsGravity = .resize; imageLayer.cornerRadius = 10; imageLayer.masksToBounds = true
        content.layer?.addSublayer(imageLayer)
        panel = NSPanel.floating(frame: .zero, content: content, level: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1),
                                 collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle], ignoresMouseEvents: true)
        panel.isReleasedWhenClosed = false; panel.animationBehavior = .none
    }

    func show(_ w: Window, fadeIn: Bool) {
        guard !w.isWindowless, !w.isMinimized, !w.app.isHidden, w.isOnVisibleSpace, w.frame.width > 0 else { hide(); return }
        self.fadeIn = fadeIn
        let rect = Screens.toAppKit(w.frame)
        if windowId != w.windowId { windowId = w.windowId; hasLiveFrame = false }
        panel.setFrame(rect, display: false)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        imageLayer.frame = CGRect(origin: .zero, size: rect.size)
        if !hasLiveFrame, let image = w.thumbnail { imageLayer.contents = image }
        CATransaction.commit()
        if hasLiveFrame || w.thumbnail != nil { reveal() } else { panel.orderOut(nil) }
    }

    func showLiveFrame(_ surface: IOSurface, windowId wid: CGWindowID) {
        guard wid == windowId else { return }
        hasLiveFrame = true
        CATransaction.begin(); CATransaction.setDisableActions(true); imageLayer.contents = surface; CATransaction.commit()
        reveal()
    }

    func hide() { windowId = nil; hasLiveFrame = false; imageLayer.contents = nil; panel.orderOut(nil) }

    private func reveal() {
        guard !panel.isVisible else { return }
        panel.alphaValue = fadeIn ? 0 : 1; panel.orderFront(nil)
        if fadeIn { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 } }
    }
}
