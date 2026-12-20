import AppKit
import Darwin
import QuartzCore
import SwiftUI
import XCastKit

final class LauncherPanel: NSPanel {
    var keyDownHandler: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        isFloatingPanel = true; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovableByWindowBackground = true; isReleasedWhenClosed = false; hidesOnDeactivate = false
        backgroundColor = .clear; isOpaque = false; hasShadow = true; animationBehavior = .none
        lockSize(contentRect.size)
    }

    func lockSize(_ size: NSSize) { minSize = size; maxSize = size; contentMinSize = size; contentMaxSize = size }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func resignKey() { super.resignKey(); onResignKey?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if keyDownHandler?(event) == true { return }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if flags == .command || flags == [.command, .shift] {
                let sel: Selector? = switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
                case "x": #selector(NSText.cut(_:))
                case "c": #selector(NSText.copy(_:))
                case "v": #selector(NSText.paste(_:))
                case "a": #selector(NSText.selectAll(_:))
                case "z": flags.contains(.shift) ? Selector(("redo:")) : Selector(("undo:"))
                default: nil
                }
                if let sel, NSApp.sendAction(sel, to: nil, from: self) { return }
            }
        }
        super.sendEvent(event)
    }
}

extension NSView {
    func firstDescendant<T: NSView>(ofType type: T.Type) -> T? {
        for s in subviews { if let m = s as? T ?? s.firstDescendant(ofType: type) { return m } }
        return nil
    }
}

final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
final class LauncherWindowController: NSObject {
    static let size = NSSize(width: XCastMetrics.launcherSize.width, height: XCastMetrics.launcherSize.height)
    static let searchSize = CGSize(width: size.width, height: XCastMetrics.headerHeight)
    static let resizeDuration: TimeInterval = 0.14
    static let teardownDelay: TimeInterval = 15

    let panel: LauncherPanel
    let viewModel: LauncherViewModel
    private(set) var previousApp: NSRunningApplication?
    private var teardownTask: Task<Void, Never>?
    private var hasInstalledContent = false

    init(environment: AppEnvironment) {
        panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: Self.searchSize))
        viewModel = LauncherViewModel(environment: environment)
        super.init()
        viewModel.controller = self
        panel.keyDownHandler = { [weak self] in self?.viewModel.handleKeyDown($0) ?? false }
        panel.onResignKey = { [weak self] in if let self, !self.viewModel.isEditing { self.hide() } }
    }

    private func ensureContent() {
        guard !hasInstalledContent else { return }
        hasInstalledContent = true
        let chrome = XCastSurfaceView(frame: NSRect(origin: .zero, size: panel.frame.size))
        chrome.autoresizingMask = [.width, .height]
        let hosting = LauncherHostingView(rootView: LauncherView(viewModel: viewModel))
        hosting.sizingOptions = []; hosting.frame = chrome.bounds; hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting); panel.contentView = chrome
    }

    var isVisible: Bool { panel.isVisible }
    func toggle() { isVisible ? hide() : show() }

    func show() {
        teardownTask?.cancel(); teardownTask = nil; ensureContent()
        let wasVisible = panel.isVisible
        if !wasVisible {
            viewModel.environment.clipboard.poll()
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front == NSRunningApplication.current ? previousApp : front
            viewModel.prepareForShow(); position(); panel.alphaValue = 0
        }
        panel.makeKeyAndOrderFront(nil)
        if !wasVisible {
            NSAnimationContext.animate(duration: 0.11) { panel.animator().alphaValue = 1 }
        }
        focusContent()
    }

    func openWorkspace(_ id: String) { if !isVisible && id != "monitor" { show() }; viewModel.openWorkspace(id) }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil); panel.alphaValue = 1; viewModel.didHide()
        teardownTask?.cancel()
        teardownTask = MainThread.after(Self.teardownDelay) { [weak self] in
            guard let self, !self.panel.isVisible else { return }
            self.teardownTask = nil; self.hasInstalledContent = false; self.panel.contentView = nil
            IconCache.purge(); FilePreviewCache.purge()
            self.viewModel.environment.modules.releaseMemory(); malloc_zone_pressure_relief(nil, 0)
        }
    }

    var searchFieldHasSelection: Bool {
        (panel.contentView?.firstDescendant(ofType: SearchTextField.self)?.currentEditor()?.selectedRange.length ?? 0) > 0
    }

    func present(_ editor: HostedEditor) {
        let wasOpen = isVisible; if !wasOpen { show() }
        viewModel.push(EditorScreen(editor: editor, closesLauncherOnExit: !wasOpen))
    }

    func dismiss(_ editor: HostedEditor) { viewModel.dismiss(editor) }

    func resize(to size: NSSize) {
        let old = panel.frame, visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? old
        let w = min(size.width, visible.width), h = min(size.height, visible.height)
        let origin = NSPoint(x: min(max(old.midX - w / 2, visible.minX), visible.maxX - w).rounded(),
                             y: min(max(old.maxY - h, visible.minY), visible.maxY - h).rounded())
        let frame = NSRect(origin: origin, size: NSSize(width: w, height: h))
        if viewModel.isEditing {
            panel.styleMask.insert(.resizable)
            panel.minSize = NSSize(width: min(960, w), height: min(480, h)); panel.maxSize = NSSize(width: 10000, height: 10000)
            panel.contentMinSize = panel.minSize; panel.contentMaxSize = panel.maxSize
        } else {
            panel.styleMask.remove(.resizable); panel.lockSize(frame.size)
        }
        guard !viewModel.isAtRoot, panel.isVisible, frame != old else { panel.setFrame(frame, display: true); return }
        NSAnimationContext.animate(duration: Self.resizeDuration) { panel.animator().setFrame(frame, display: true) }
    }

    func focusContent() {
        if let editor = viewModel.currentScreen.hostedEditor { focus(editor, attempts: 8) }
        else if viewModel.currentScreen.moduleWorkspace != nil { panel.makeFirstResponder(nil) }
        else { focusSearchField() }
    }

    private func focus(_ editor: HostedEditor, attempts: Int) {
        if editor.isAttachedToWindow { editor.focus(); return }
        guard attempts > 0 else { return }
        MainThread.next { [weak self] in
            if let self, self.viewModel.currentScreen.hostedEditor === editor { self.focus(editor, attempts: attempts - 1) }
        }
    }

    func focusSearchField() {
        MainThread.next { [weak self] in
            guard let self, let field = self.panel.contentView?.firstDescendant(ofType: SearchTextField.self) else { return }
            self.panel.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
        }
    }

    private func position() {
        guard let visible = NSScreen.underCursor?.visibleFrame else { panel.center(); return }
        let size = panel.frame.size
        let x = (visible.midX - size.width / 2).rounded()
        let y = max(visible.minY, min(visible.maxY - size.height - 20, visible.minY + visible.height * 0.62 + Self.size.height / 2 - size.height)).rounded()
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

@MainActor
final class WorkspaceInspector: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var workspace: ModuleWorkspace?

    func present(_ workspace: ModuleWorkspace, settings: @escaping @MainActor () -> Void) {
        if let window { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 944, height: 632),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window = win; self.workspace = workspace
        win.isReleasedWhenClosed = false; win.delegate = self; win.title = workspace.title
        win.contentMinSize = CGSize(width: 780, height: 480)
        let host = NSHostingView(rootView: workspace.makeView().frame(maxWidth: .infinity, maxHeight: .infinity).background(LauncherBackdrop())
            .background { Button("Settings", action: settings).keyboardShortcut(",", modifiers: .command).hidden() })
        host.sizingOptions = []; win.contentView = host; win.center()
        win.setFrameAutosaveName("XCast.Inspector." + workspace.id)
        workspace.onAppear?(); win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }

    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) {
        workspace?.onDisappear?(); window?.contentView = nil; window?.delegate = nil; workspace = nil; window = nil
    }
}
