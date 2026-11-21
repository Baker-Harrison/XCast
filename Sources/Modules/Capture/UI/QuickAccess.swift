import AppKit
import XCastKit

@MainActor
final class QuickAccess {
    unowned let services: CaptureServices
    private(set) var cards: [QACard] = []
    private let margin: CGFloat = 20
    private let spacing: CGFloat = 12

    init(services: CaptureServices) {
        self.services = services
    }

    func show(_ item: CaptureItem) {
        let card = QACard(services: services, item: item)
        cards.insert(card, at: 0)
        if cards.count > 6, let old = cards.last { remove(old, animated: false) }
        layout(newCard: card)
    }

    func remove(_ card: QACard, animated: Bool = true) {
        guard let i = cards.firstIndex(where: { $0 === card }) else { return }
        cards.remove(at: i)
        card.cancelTimer()
        if animated {
            let left = services.config.qaPosition == .left
            var f = card.frame
            f.origin.x += left ? -(f.width + margin) : (f.width + margin)
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                card.animator().setFrame(f, display: true)
                card.animator().alphaValue = 0
            }, completionHandler: { Task { @MainActor in card.orderOut(nil) } })
        } else {
            card.orderOut(nil)
        }
        layout(newCard: nil)
    }

    func closeAll() { cards.forEach { remove($0, animated: false) } }

    private func layout(newCard: QACard?) {
        let screen = NSScreen.under()
        let vf = screen.visibleFrame
        let left = services.config.qaPosition == .left
        var y = vf.minY + margin
        for card in cards {
            let s = card.frame.size
            let x = left ? vf.minX + margin : vf.maxX - margin - s.width
            let target = NSRect(x: x, y: y, width: s.width, height: s.height)
            if card === newCard {
                var start = target
                start.origin.x += left ? -(s.width + margin) : (s.width + margin)
                card.setFrame(start, display: false)
                card.alphaValue = 1
                card.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.25
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    card.animator().setFrame(target, display: true)
                }
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    card.animator().setFrame(target, display: true)
                }
            }
            y += s.height + spacing
            if y > vf.maxY - 100 { break }
        }
    }
}

final class QACard: NSPanel {
    unowned let services: CaptureServices
    let itemID: UUID
    private var timer: Timer?
    var cardView: QACardView!

    init(services: CaptureServices, item: CaptureItem) {
        self.services = services
        itemID = item.id
        let maxW: CGFloat = 250, maxH: CGFloat = 170
        let aspect = CGFloat(max(1, item.width)) / CGFloat(max(1, item.height))
        var w = maxW, h = maxW / aspect
        if h > maxH { h = maxH; w = maxH * aspect }
        w = max(w, 190); h = max(h, 110)
        super.init(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
        CaptureChrome.mark(self)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        cardView = QACardView(frame: NSRect(x: 0, y: 0, width: w, height: h), card: self, services: services, item: item)
        contentView = cardView
        startTimer()
    }

    var item: CaptureItem? { services.history.item(id: itemID) }

    func startTimer() {
        cancelTimer()
        let cfg = services.config
        guard cfg.qaAutoClose, cfg.qaAutoCloseSeconds > 0 else { return }
        timer = MainThread.once(after: TimeInterval(cfg.qaAutoCloseSeconds)) { [weak self] in
            guard let self else { return }
            self.services.quickAccess.remove(self)
        }
    }
    func cancelTimer() { timer?.invalidate(); timer = nil }

    override var canBecomeKey: Bool { false }
}

final class QACardView: NSView, NSDraggingSource {
    weak var card: QACard?
    unowned let services: CaptureServices
    let item: CaptureItem
    private let imageLayer = CALayer()
    private let overlay = NSView()
    private var downPoint: NSPoint?

    init(frame: NSRect, card: QACard, services: CaptureServices, item: CaptureItem) {
        self.card = card
        self.services = services
        self.item = item
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        layer?.borderWidth = 1

        imageLayer.frame = bounds
        imageLayer.contentsGravity = .resizeAspect
        services.history.thumbnail(item) { [weak self] img in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.15)
            self.imageLayer.contents = img
            CATransaction.commit()
        }
        imageLayer.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        layer?.addSublayer(imageLayer)

        overlay.frame = bounds
        overlay.wantsLayer = true
        overlay.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        overlay.alphaValue = 0
        addSubview(overlay)

        let isImage = item.kind == .image
        let copy = pill("Copy", #selector(copyAction))
        let save = pill(services.config.saveToDisk ? "Show" : "Save", #selector(saveAction))
        let midY = bounds.midY
        copy.frame = NSRect(x: bounds.midX - 84, y: midY - 15, width: 80, height: 30)
        save.frame = NSRect(x: bounds.midX + 4, y: midY - 15, width: 80, height: 30)
        overlay.addSubview(copy)
        overlay.addSubview(save)

        corner("xmark", #selector(closeAction), at: NSPoint(x: 6, y: bounds.height - 30), tip: "Close")
        if isImage {
            corner("pin.fill", #selector(pinAction), at: NSPoint(x: bounds.width - 30, y: bounds.height - 30), tip: "Pin to screen")
            corner("pencil", #selector(annotateAction), at: NSPoint(x: 6, y: 6), tip: "Annotate")
            corner("text.viewfinder", #selector(ocrAction), at: NSPoint(x: 36, y: 6), tip: "Copy text (OCR)")
        } else {
            corner("play.fill", #selector(openAction), at: NSPoint(x: bounds.width - 30, y: bounds.height - 30), tip: "Open")
            if item.kind == .video {
                corner("scissors", #selector(editVideoAction), at: NSPoint(x: 6, y: 6), tip: "Edit video")
            }
        }
        corner("trash", #selector(deleteAction), at: NSPoint(x: bounds.width - 30, y: 6), tip: "Delete")

        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    private func pill(_ title: String, _ sel: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: sel)
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        b.layer?.cornerRadius = 15
        b.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.black])
        return b
    }

    private func corner(_ symbol: String, _ sel: Selector, at p: NSPoint, tip: String) {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: sel)
        b.isBordered = false
        b.contentTintColor = .white
        b.symbolConfiguration = .init(pointSize: 12, weight: .bold)
        b.wantsLayer = true
        b.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        b.layer?.cornerRadius = 12
        b.frame = NSRect(x: p.x, y: p.y, width: 24, height: 24)
        b.toolTip = tip
        overlay.addSubview(b)
    }

    override func mouseEntered(with event: NSEvent) {
        card?.cancelTimer()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; overlay.animator().alphaValue = 1 }
    }
    override func mouseExited(with event: NSEvent) {
        card?.startTimer()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; overlay.animator().alphaValue = 0 }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        downPoint = e.locationInWindow
        if e.clickCount == 2 {
            if item.kind == .image { annotateAction() } else { openAction() }
        }
    }

    override func mouseDragged(with e: NSEvent) {
        guard let d = downPoint else { return }
        let p = e.locationInWindow
        guard hypot(p.x - d.x, p.y - d.y) > 4 else { return }
        downPoint = nil
        let url = services.history.shareURL(item)
        let di = NSDraggingItem(pasteboardWriter: url as NSURL)
        di.setDraggingFrame(bounds, contents: services.history.thumbnail(item))
        beginDraggingSession(with: [di], event: e, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation != [] { closeAction() }
    }

    private func close() { if let card { services.quickAccess.remove(card) } }
    private var current: CaptureItem { services.history.item(id: item.id) ?? item }

    @objc func closeAction() { close() }

    @objc func copyAction() {
        if item.kind == .image, let img = services.history.image(current) {
            services.clipboard.copy(img)
        } else {
            services.clipboard.copyFile(services.history.shareURL(current))
        }
        services.showHUD("Copied to clipboard")
        close()
    }

    @objc func saveAction() {
        services.history.flushWrites()
        var it = current
        if let s = it.savedURL, FileManager.default.fileExists(atPath: s.path) {
            NSWorkspace.shared.activateFileViewerSelecting([s])
        } else if it.kind == .image, let img = services.history.image(it), let u = services.coordinator.saveToDisk(img) {
            it.savedPath = u.path
            services.history.update(it)
            services.showHUD("Saved to \(u.deletingLastPathComponent().lastPathComponent)")
        } else {
            let src = services.history.url(it)
            let cfg = services.config
            let dest = FileNamer.unique(dir: cfg.saveDirectoryURL, base: FileNamer.name(prefix: cfg.filePrefix), ext: src.pathExtension)
            if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                it.savedPath = dest.path
                services.history.update(it)
                services.showHUD("Saved")
            }
        }
        close()
    }

    @objc func pinAction() {
        if let img = services.history.image(current) { services.pins.pin(img, scale: CGFloat(item.scale)) }
        close()
    }

    @objc func annotateAction() {
        if let img = services.history.image(current) { services.annotator.open(image: img, item: current) }
        close()
    }

    @objc func ocrAction() {
        guard let img = services.history.image(current) else { return }
        let services = self.services
        Task { @MainActor in
            let text = await services.recognizeText(img)
            if text.isEmpty {
                services.showHUD("No text found", symbol: "text.magnifyingglass")
            } else {
                services.clipboard.copyText(text)
                services.showHUD("Text copied", symbol: "text.viewfinder")
            }
        }
    }

    @objc func openAction() { NSWorkspace.shared.open(services.history.shareURL(current)) }

    @objc func editVideoAction() {
        services.videoEditor.open(current)
        close()
    }

    @objc func deleteAction() {
        if let s = current.savedURL { try? FileManager.default.trashItem(at: s, resultingItemURL: nil) }
        services.history.delete(current)
        close()
    }
}
