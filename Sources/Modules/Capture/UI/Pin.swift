import AppKit

@MainActor
final class PinManager {
    unowned let services: CaptureServices
    private(set) var all: [PinWindow] = []

    init(services: CaptureServices) {
        self.services = services
    }

    func pin(_ img: CGImage, scale: CGFloat) {
        let w = PinWindow(services: services, image: img, scale: scale)
        all.append(w)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func unlockAll() {
        all.forEach { $0.locked = false }
    }

    func closeAll() {
        all.forEach { $0.closePin() }
    }

    fileprivate func remove(_ window: PinWindow) {
        all.removeAll { $0 === window }
    }
}

final class PinWindow: NSPanel {
    unowned let services: CaptureServices
    let image: CGImage
    let baseSize: CGSize
    private var zoom: CGFloat = 1
    private var pinView: PinView!
    var locked = false {
        didSet { ignoresMouseEvents = locked; pinView.needsDisplay = true }
    }

    init(services: CaptureServices, image: CGImage, scale: CGFloat) {
        self.services = services
        self.image = image
        var size = CGSize(width: CGFloat(image.width) / max(scale, 1), height: CGFloat(image.height) / max(scale, 1))
        let vf = NSScreen.under().visibleFrame
        let fit = min(1, (vf.width * 0.7) / size.width, (vf.height * 0.7) / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        baseSize = size
        let origin = NSPoint(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2)
        super.init(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        pinView = PinView(frame: NSRect(origin: .zero, size: size), window: self)
        pinView.autoresizingMask = [.width, .height]
        contentView = pinView
        contentAspectRatio = size
    }

    override var canBecomeKey: Bool { true }

    func setZoom(_ z: CGFloat) {
        zoom = min(max(z, 0.1), 8)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let s = CGSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        setFrame(NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height), display: true)
    }

    func zoomBy(_ factor: CGFloat) { setZoom(zoom * factor) }

    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 53: closePin()
        case 24: zoomBy(1.15)
        case 27: zoomBy(1 / 1.15)
        case 29: setZoom(1)
        default:
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "c" { copyImage() }
            else if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "w" { closePin() }
            else { super.keyDown(with: e) }
        }
    }

    @MainActor func closePin() {
        orderOut(nil)
        services.pins.remove(self)
    }

    @MainActor func copyImage() {
        services.clipboard.copy(image)
        services.showHUD("Copied")
    }

    @MainActor func menu() -> NSMenu {
        let m = NSMenu()
        func add(_ t: String, _ a: @escaping () -> Void) {
            let i = ClosureMenuItem(title: t, action: a)
            m.addItem(i)
        }
        add("Copy") { [weak self] in self?.copyImage() }
        add("Save As…") { [weak self] in
            guard let self else { return }
            let cfg = self.services.config
            let p = NSSavePanel()
            p.allowedContentTypes = [cfg.imageFormat.utType]
            p.nameFieldStringValue = FileNamer.name(prefix: cfg.filePrefix) + "." + cfg.imageFormat.ext
            if p.runModal() == .OK, let u = p.url {
                try? ImageExport.write(self.image, to: u, format: cfg.imageFormat, quality: cfg.jpgQuality)
            }
        }
        add("Annotate") { [weak self] in
            guard let self else { return }
            self.services.annotator.open(image: self.image, item: nil)
        }
        m.addItem(.separator())
        let op = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in [100, 75, 50, 25] {
            let i = ClosureMenuItem(title: "\(v)%") { [weak self] in self?.alphaValue = CGFloat(v) / 100 }
            i.state = Int((alphaValue * 100).rounded()) == v ? .on : .off
            sub.addItem(i)
        }
        op.submenu = sub
        m.addItem(op)
        add("Actual Size") { [weak self] in self?.setZoom(1) }
        add("Lock (Click-Through)") { [weak self] in
            self?.locked = true
            self?.services.showHUD("Pinned image locked. Unlock from Capture in XCast’s menu.", symbol: "lock.fill")
        }
        m.addItem(.separator())
        add("Close") { [weak self] in self?.closePin() }
        return m
    }
}

final class PinView: NSView {
    unowned let pin: PinWindow
    private var hover = false
    private let closeButton: NSButton

    init(frame: NSRect, window: PinWindow) {
        pin = window
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")!, target: nil, action: nil)
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.contents = window.image
        layer?.contentsGravity = .resize
        layer?.minificationFilter = .trilinear
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.symbolConfiguration = .init(pointSize: 18, weight: .bold)
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.isHidden = true
        closeButton.autoresizingMask = [.maxXMargin, .minYMargin]
        closeButton.frame = NSRect(x: 6, y: frame.height - 30, width: 24, height: 24)
        addSubview(closeButton)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    @objc func closeTapped() { pin.closePin() }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.borderWidth = hover ? 2 : 0 }

    override func mouseEntered(with event: NSEvent) { hover = true; closeButton.isHidden = false; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; closeButton.isHidden = true; needsDisplay = true }

    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { pin.setZoom(1) }
        else { window?.performDrag(with: e) }
    }

    override func scrollWheel(with e: NSEvent) {
        let d = e.scrollingDeltaY
        guard d != 0 else { return }
        if e.modifierFlags.contains(.option) {
            pin.alphaValue = min(1, max(0.1, pin.alphaValue + (d > 0 ? 0.05 : -0.05)))
        } else {
            pin.zoomBy(d > 0 ? 1.04 : 1 / 1.04)
        }
    }

    override func magnify(with e: NSEvent) { pin.zoomBy(1 + e.magnification) }

    override func rightMouseDown(with e: NSEvent) {
        NSMenu.popUpContextMenu(pin.menu(), with: e, for: self)
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let closure: () -> Void
    init(title: String, key: String = "", action: @escaping () -> Void) {
        closure = action
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { closure = {}; super.init(coder: coder) }
    @objc private func run() { closure() }
}
