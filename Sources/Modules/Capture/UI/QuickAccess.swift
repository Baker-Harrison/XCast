import AppKit
import SwiftUI
import XCastKit

@MainActor
final class QuickAccess {
    unowned let services: CaptureServices
    private(set) var cards: [QACard] = []
    private let margin: CGFloat = 20, spacing: CGFloat = 12

    init(services: CaptureServices) { self.services = services }

    func show(_ item: CaptureItem) {
        let card = QACard(services: services, item: item)
        cards.insert(card, at: 0)
        if cards.count > 6, let old = cards.last { remove(old, animated: false) }
        layout(newCard: card)
    }

    func remove(_ card: QACard, animated: Bool = true) {
        guard let i = cards.firstIndex(where: { $0 === card }) else { return }
        cards.remove(at: i); card.cancelTimer()
        if animated {
            let left = services.config.qaPosition == .left
            var f = card.panel.frame; f.origin.x += left ? -(f.width + margin) : (f.width + margin)
            NSAnimationContext.animate(duration: 0.14, { card.panel.animator().setFrame(f, display: true); card.panel.animator().alphaValue = 0 }, completion: { card.panel.orderOut(nil) })
        } else { card.panel.orderOut(nil) }
        layout(newCard: nil)
    }

    func closeAll() { cards.forEach { remove($0, animated: false) } }

    private func layout(newCard: QACard?) {
        guard let vf = NSScreen.underCursor?.visibleFrame else { return }
        let left = services.config.qaPosition == .left
        var y = vf.minY + margin
        for card in cards {
            let s = card.panel.frame.size
            let target = NSRect(x: left ? vf.minX + margin : vf.maxX - margin - s.width, y: y, width: s.width, height: s.height)
            if card === newCard {
                var start = target; start.origin.x += left ? -(s.width + margin) : (s.width + margin)
                card.panel.setFrame(start, display: false); card.panel.alphaValue = 1; card.panel.orderFrontRegardless()
                NSAnimationContext.animate(duration: 0.16) { card.panel.animator().setFrame(target, display: true) }
            } else {
                NSAnimationContext.animate(duration: 0.2) { card.panel.animator().setFrame(target, display: true) }
            }
            y += s.height + spacing
            if y > vf.maxY - 100 { break }
        }
    }
}

@MainActor
final class QACard {
    unowned let services: CaptureServices
    let itemID: UUID, panel: NSPanel
    private var timer: Timer?

    init(services: CaptureServices, item: CaptureItem) {
        self.services = services; itemID = item.id
        let aspect = CGFloat(max(1, item.width)) / CGFloat(max(1, item.height))
        var w: CGFloat = 250, h = 250 / aspect
        if h > 170 { h = 170; w = 170 * aspect }
        w = max(w, 190); h = max(h, 110)
        panel = NSPanel.floating(frame: NSRect(x: 0, y: 0, width: w, height: h), level: .floating, isCaptureChrome: true)
        panel.isMovable = false; panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: QACardView(card: self, services: services, item: item))
        startTimer()
    }

    func startTimer() {
        cancelTimer()
        let cfg = services.config
        guard cfg.qaAutoClose, cfg.qaAutoCloseSeconds > 0 else { return }
        timer = MainThread.once(after: TimeInterval(cfg.qaAutoCloseSeconds)) { [weak self] in if let self { self.services.quickAccess.remove(self) } }
    }
    func cancelTimer() { timer?.invalidate(); timer = nil }
}

private struct QACardView: View {
    weak var card: QACard?
    let services: CaptureServices, item: CaptureItem
    @State private var thumb: NSImage?
    @State private var hovering = false

    private var current: CaptureItem { services.history.item(id: item.id) ?? item }
    private func close() { if let card { services.quickAccess.remove(card) } }

    var body: some View {
        ZStack {
            Color.black.opacity(0.85)
            if let thumb { Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit) }
            if hovering {
                Color.black.opacity(0.45)
                HStack(spacing: 8) {
                    pill("Copy") { services.copy(current, hud: true); close() }
                    pill(services.config.saveToDisk ? "Show" : "Save") { saveAction() }
                }
                VStack {
                    HStack {
                        corner("xmark", "Close") { close() }
                        Spacer()
                        if item.kind == .image { corner("pin.fill", "Pin to screen") { services.pin(current); close() } }
                        else { corner("play.fill", "Open") { services.open(current); close() } }
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        if item.kind == .image {
                            corner("pencil", "Annotate") { services.open(current); close() }
                            corner("text.viewfinder", "Copy text (OCR)") { services.ocr(current) }
                        } else if item.kind == .video {
                            corner("scissors", "Edit video") { services.open(current); close() }
                        }
                        Spacer()
                        corner("trash", "Delete") { services.trash(current); close() }
                    }
                }.padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 1))
        .onHover { inside in
            if inside { card?.cancelTimer() } else { card?.startTimer() }
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
        .onTapGesture(count: 2) { services.open(current); close() }
        .onDrag { NSItemProvider(contentsOf: services.history.shareURL(current)) ?? NSItemProvider() }
        .task(id: item.id) { services.history.thumbnail(item) { thumb = $0 } }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                .frame(width: 80, height: 30).background(Capsule().fill(Color.white.opacity(0.92)))
        }.buttonStyle(.plain)
    }

    private func corner(_ symbol: String, _ tip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24).background(Circle().fill(Color.black.opacity(0.5)))
        }.buttonStyle(.plain).help(tip)
    }

    private func saveAction() {
        var it = current
        if let s = it.savedURL, FileManager.default.fileExists(atPath: s.path) { NSWorkspace.shared.activateFileViewerSelecting([s]) }
        else if it.kind == .image, let img = services.history.image(it), let u = services.coordinator.saveToDisk(img) {
            it.savedPath = u.path; services.history.update(it); services.showHUD("Saved to \(u.deletingLastPathComponent().lastPathComponent)")
        } else if services.exportCopy(of: it) != nil { services.showHUD("Saved") }
        close()
    }
}
