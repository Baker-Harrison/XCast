import AppKit
import SwiftUI
import XCastKit

@MainActor
final class EditorModel: ObservableObject {
    @Published var tool: Tool = .arrow { didSet { if tool != oldValue { canvas?.toolChanged(tool) } } }
    @Published var color: NSColor = .systemRed { didSet { if color != oldValue { canvas?.applyToSelection { $0.color = self.color } } } }
    @Published var lineWidth: CGFloat = 6 { didSet { if lineWidth != oldValue { canvas?.applyToSelection { $0.lineWidth = self.lineWidth } } } }
    @Published var fontSize: CGFloat = 32 { didSet { if fontSize != oldValue { canvas?.applyToSelection { if $0.tool == .text || $0.tool == .counter { $0.fontSize = self.fontSize } } } } }
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var cropPending = false
    @Published var saveFailed = false
    weak var canvas: CanvasView?
    static let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple, .systemPink, .white, .black]
}

struct EditorState: Equatable { var annotations: [Annotation] = [], crop: CGRect? }

@MainActor
final class EditorSession {
    unowned let services: CaptureServices
    let model = EditorModel(), canvas: CanvasView
    var item: CaptureItem?, fileURL: URL?
    private(set) var hosted: HostedEditor!
    private var saveGeneration = 0, autoSaveTask: Task<Void, Never>?

    init(services: CaptureServices, image: CGImage, item: CaptureItem?, fileURL: URL?) {
        self.services = services; self.item = item; self.fileURL = fileURL
        let scale = CGFloat(item?.scale ?? Double(NSScreen.main?.backingScaleFactor ?? 2))
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: min(max(CGFloat(image.width) / scale + 80, 1040), visible.width * 0.95), height: min(max(CGFloat(image.height) / scale + 150, 600), visible.height * 0.9))
        canvas = CanvasView(image: image, scale: scale, model: model)
        let toolbar = NSHostingView(rootView: EditorToolbar(model: model, session: self)), container = NSView()
        for v in [toolbar, canvas] { v.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(v) }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: container.topAnchor), toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor), toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor), toolbar.heightAnchor.constraint(equalToConstant: 52),
            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor), canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor), canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor), canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        hosted = HostedEditor(title: "Annotate", preferredSize: size, contentView: container, footerHints: [.init(keys: "⌘P", label: "Pin"), .init(keys: "⌘Z", label: "Undo")], showsFooter: false,
                              focus: { [weak self] in self?.canvas.window?.makeFirstResponder(self?.canvas) }, handleKey: { [weak self] in self?.handleKey($0) ?? false },
                              handleEscape: { [weak self] in self?.respondToEscape() ?? .exit }, saveChanges: { [weak self] in self?.save() }, didClose: { [weak self] in self?.didClose() })
        canvas.onEdit = { [weak self] in self?.scheduleAutoSave(immediate: $0) }
        if services.config.saveToDisk, item != nil, item?.savedURL == nil { persist(showHUD: false) } else { services.clipboard.copy(image) }
    }

    func done() { canvas.commitText(); flushPendingAutoSave(); services.context.host.dismissEditor(hosted) }

    func respondToEscape() -> HostedEditor.EscapeResponse {
        switch EditorEscapePolicy.action(isEditingText: canvas.isEditingText, isCropping: canvas.isCropping, hasUnsavedChanges: false) {
        case .commitText: canvas.commitText(); return .consumed
        case .cancelCrop: canvas.cancelCrop(); return .consumed
        case .confirmDiscard, .exit: flushPendingAutoSave(); return .exit
        }
    }

    private func scheduleAutoSave(immediate: Bool) {
        autoSaveTask?.cancel(); autoSaveTask = nil
        if immediate { persist(showHUD: false); return }
        autoSaveTask = MainThread.after(0.15) { [weak self] in self?.autoSaveTask = nil; self?.persist(showHUD: false) }
    }
    func flushPendingAutoSave() { autoSaveTask?.cancel(); autoSaveTask = nil; if canvas.dirty { persist(showHUD: false) } }
    private func didClose() { canvas.commitText(); flushPendingAutoSave(); services.annotator.sessions.removeAll { $0 === self } }

    func handleKey(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command) else { return false }
        let c = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if canvas.isEditingText, ["c", "v", "x", "a", "z"].contains(c) { return false }
        switch c {
        case "z": e.modifierFlags.contains(.shift) ? canvas.redo() : canvas.undo(); return true
        case "c": if let img = canvas.renderFinal() { services.clipboard.copy(img); services.showHUD("Copied to clipboard") }; return true
        case "s": e.modifierFlags.contains(.shift) ? saveAs() : save(); return true
        case "p": pin(); return true
        default: return false
        }
    }

    func pin() { if let img = canvas.renderFinal() { services.pins.pin(img, scale: canvas.imageScale) } }
    func save() { persist(showHUD: true) }

    private var saveWaiters: [CheckedContinuation<Void, Never>] = []
    func waitForSave() async {
        if canvas.savingState != nil { await withCheckedContinuation { saveWaiters.append($0) } }
    }

    private func finishSave() {
        canvas.savingState = nil
        saveWaiters.forEach { $0.resume() }
        saveWaiters.removeAll()
    }

    private func persist(showHUD: Bool) {
        guard canvas.savingState != canvas.state else { return }
        autoSaveTask?.cancel(); autoSaveTask = nil; guard let img = canvas.renderFinal() else { return }
        services.clipboard.copy(img); saveGeneration += 1; let gen = saveGeneration, state = canvas.state
        canvas.savingState = state
        let saved: @MainActor @Sendable (Bool) -> Void = { [weak self, weak services] ok in
            guard self?.saveGeneration == gen || self == nil else { return }; self?.model.saveFailed = !ok
            if ok { self?.canvas.savedState = state }
            self?.finishSave()
            if !ok { services?.coordinator.report(CaptureError.failed("Could not save screenshot")) } else if showHUD { services?.showHUD("Saved") }
        }
        let cfg = services.config
        if let u = fileURL {
            services.history.writeImage(img, to: u, format: ImageFormat.from(u), quality: cfg.jpgQuality, onSaved: saved)
        } else if let it = item {
            let existing = it.savedURL, saveURL = existing ?? (cfg.saveToDisk ? services.coordinator.reserveSaveURL(ext: cfg.imageFormat.ext) : nil)
            let reserved = existing == nil && saveURL != nil, fmt = saveURL.map { ImageFormat.from($0, fallback: cfg.imageFormat) } ?? cfg.imageFormat
            services.history.replaceImage(it, with: img, saveTo: saveURL, format: fmt, quality: cfg.jpgQuality) { [weak services] ok in
                if reserved, let saveURL { services?.coordinator.releaseSaveURL(saveURL) }; saved(ok)
            }
            item = services.history.item(id: it.id) ?? it
        } else {
            let saveURL = cfg.saveToDisk ? services.coordinator.reserveSaveURL(ext: cfg.imageFormat.ext) : nil
            item = services.history.add(image: img, scale: canvas.imageScale, format: cfg.imageFormat, quality: cfg.jpgQuality, saveTo: saveURL) { [weak services] ok in
                if let saveURL { services?.coordinator.releaseSaveURL(saveURL) }; saved(ok)
            }
        }
    }

    func saveAs() {
        guard let img = canvas.renderFinal() else { return }; let cfg = services.config
        guard let u = FileDialogs.saveFile(name: FileNamer.name(prefix: cfg.filePrefix) + "." + cfg.imageFormat.ext, types: ImageFormat.allCases.map(\.utType), directory: cfg.saveDirectoryURL) else { return }
        do { try ImageExport.write(img, to: u, format: ImageFormat.from(u), quality: cfg.jpgQuality); saveGeneration += 1; finishSave(); model.saveFailed = false; canvas.markClean() }
        catch { model.saveFailed = true; services.coordinator.report(error) }
    }
}

@MainActor
final class Annotator {
    unowned let services: CaptureServices
    fileprivate(set) var sessions: [EditorSession] = []
    init(services: CaptureServices) { self.services = services }
    func open(image: CGImage, item: CaptureItem?, fileURL: URL? = nil) { let s = EditorSession(services: services, image: image, item: item, fileURL: fileURL); sessions.append(s); services.context.host.presentEditor(s.hosted) }
    func closeAll() { sessions.forEach { services.context.host.dismissEditor($0.hosted) } }
}
