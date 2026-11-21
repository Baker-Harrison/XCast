import AppKit
import SwiftUI
import Combine
import XCastKit

@MainActor
final class EditorModel: ObservableObject {
    @Published var tool: Tool = .arrow
    @Published var color: NSColor = .systemRed
    @Published var lineWidth: CGFloat = 6
    @Published var fontSize: CGFloat = 32
    @Published var bg = BackgroundSettings()
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var cropPending = false
    @Published var hasSelection = false
    weak var canvas: CanvasView?

    static let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple, .systemPink, .white, .black]
}

struct EditorState: Equatable {
    var annotations: [Annotation] = []
    var crop: CGRect?
}

final class CanvasOverlay: NSView {
    unowned let canvas: CanvasView
    let live: Bool
    init(canvas: CanvasView, live: Bool = false) {
        self.canvas = canvas
        self.live = live
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if live { canvas.drawLive(ctx, origin: frame.origin) } else { canvas.drawOverlay(ctx) }
    }
}

@MainActor
final class EditorSession {
    unowned let services: CaptureServices
    let model = EditorModel()
    let canvas: CanvasView
    var item: CaptureItem?
    var fileURL: URL?
    private(set) var hosted: HostedEditor!

    init(services: CaptureServices, image: CGImage, item: CaptureItem?, fileURL: URL?) {
        self.services = services
        self.item = item
        self.fileURL = fileURL
        let scale = CGFloat(item?.scale ?? Double(NSScreen.main?.backingScaleFactor ?? 2))
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let points = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let size = CGSize(width: min(max(points.width + 80, 1040), visible.width * 0.95),
                          height: min(max(points.height + 150, 600), visible.height * 0.9))
        canvas = CanvasView(image: image, scale: scale, model: model)
        let toolbar = NSHostingView(rootView: EditorToolbar(model: model, session: self))
        let container = NSView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(toolbar)
        container.addSubview(canvas)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: container.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: EditorToolbar.height),
            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        hosted = HostedEditor(
            title: "Annotate",
            preferredSize: size,
            contentView: container,
            footerHints: [
                .init(keys: "⌘S", label: "Save"),
                .init(keys: "⌘C", label: "Copy"),
                .init(keys: "⌘P", label: "Pin"),
                .init(keys: "⌘Z", label: "Undo"),
            ],
            focus: { [weak self] in self?.focusCanvas() },
            handleKey: { [weak self] event in self?.handleKey(event) ?? false },
            handleEscape: { [weak self] in self?.respondToEscape() ?? .exit },
            saveChanges: { [weak self] in self?.save() },
            didClose: { [weak self] in self.map { $0.services.annotator.sessionClosed($0) } })
    }

    private func focusCanvas() {
        canvas.window?.makeFirstResponder(canvas)
    }

    func respondToEscape() -> HostedEditor.EscapeResponse {
        switch EditorEscapePolicy.action(isEditingText: canvas.isEditingText, isCropping: canvas.isCropping,
                                         hasUnsavedChanges: canvas.dirty) {
        case .commitText:
            canvas.commitText()
            return .consumed
        case .cancelCrop:
            canvas.cancelCrop()
            return .consumed
        case .confirmDiscard:
            return .confirmDiscard
        case .exit:
            return .exit
        }
    }

    func handleKey(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command) else { return false }
        let c = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let shift = e.modifierFlags.contains(.shift)
        if canvas.isEditingText, ["c", "v", "x", "a", "z"].contains(c) { return false }
        switch c {
        case "z": shift ? canvas.redo() : canvas.undo(); return true
        case "c": copyImage(); return true
        case "s": shift ? saveAs() : save(); return true
        case "p": pin(); return true
        default: return false
        }
    }

    func copyImage() {
        guard let img = canvas.renderFinal() else { return }
        services.clipboard.copy(img)
        services.showHUD("Copied to clipboard")
    }

    func pin() {
        guard let img = canvas.renderFinal() else { return }
        services.pins.pin(img, scale: canvas.imageScale)
    }

    func save() {
        guard let img = canvas.renderFinal() else { return }
        let cfg = services.config
        if let u = fileURL {
            let fmt = ImageFormat(rawValue: u.pathExtension.lowercased()) ?? (u.pathExtension.lowercased() == "jpeg" ? .jpg : .png)
            try? ImageExport.write(img, to: u, format: fmt, quality: cfg.jpgQuality)
            services.showHUD("Saved \(u.lastPathComponent)")
        } else if var it = item {
            services.history.replaceImage(it, with: img)
            it = services.history.item(id: it.id) ?? it
            if let s = it.savedURL {
                let fmt = ImageFormat(rawValue: s.pathExtension.lowercased()) ?? cfg.imageFormat
                try? ImageExport.write(img, to: s, format: fmt, quality: cfg.jpgQuality)
            } else if let u = services.coordinator.saveToDisk(img) {
                it.savedPath = u.path
                services.history.update(it)
            }
            item = it
            services.showHUD("Saved")
        } else {
            let it = services.history.add(image: img, scale: canvas.imageScale)
            var it2 = it
            if let u = services.coordinator.saveToDisk(img) { it2.savedPath = u.path; services.history.update(it2) }
            item = it2
            services.showHUD("Saved")
        }
        canvas.markClean()
    }

    func saveAs() {
        guard let img = canvas.renderFinal() else { return }
        let cfg = services.config
        let p = NSSavePanel()
        p.allowedContentTypes = ImageFormat.allCases.map(\.utType)
        p.nameFieldStringValue = FileNamer.name(prefix: cfg.filePrefix) + "." + cfg.imageFormat.ext
        p.directoryURL = cfg.saveDirectoryURL
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] r in
            guard r == .OK, let u = p.url else { return }
            let fmt = ImageFormat(rawValue: u.pathExtension.lowercased()) ?? (u.pathExtension.lowercased() == "jpeg" ? .jpg : .png)
            try? ImageExport.write(img, to: u, format: fmt, quality: cfg.jpgQuality)
            self?.canvas.markClean()
        }
        if let window = canvas.window {
            p.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(p.runModal())
        }
    }
}

@MainActor
final class Annotator {
    unowned let services: CaptureServices
    private(set) var sessions: [EditorSession] = []

    init(services: CaptureServices) {
        self.services = services
    }

    func open(image: CGImage, item: CaptureItem?, fileURL: URL? = nil) {
        let session = EditorSession(services: services, image: image, item: item, fileURL: fileURL)
        sessions.append(session)
        services.context.host.presentEditor(session.hosted)
    }

    func closeAll() {
        for session in sessions { services.context.host.dismissEditor(session.hosted) }
    }

    fileprivate func sessionClosed(_ session: EditorSession) {
        sessions.removeAll { $0 === session }
    }
}
