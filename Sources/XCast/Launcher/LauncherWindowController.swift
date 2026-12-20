import AppKit
import Darwin
import QuartzCore
import SwiftUI
import XCastKit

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
        panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: LauncherWindowController.searchSize))
        viewModel = LauncherViewModel(environment: environment)
        super.init()
        viewModel.controller = self

        panel.keyDownHandler = { [weak self] event in
            self?.viewModel.handleKeyDown(event) ?? false
        }
        panel.onResignKey = { [weak self] in
            guard let self, !self.viewModel.isEditing else { return }
            self.hide()
        }
    }

    private func ensureContent() {
        guard !hasInstalledContent else { return }
        hasInstalledContent = true
        let chrome = XCastSurfaceView(frame: NSRect(origin: .zero, size: panel.frame.size))
        chrome.autoresizingMask = [.width, .height]

        let hosting = LauncherHostingView(rootView: LauncherView(viewModel: viewModel).background(LauncherBackdrop()))
        hosting.sizingOptions = []
        hosting.frame = chrome.bounds
        hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting)
        panel.contentView = chrome
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        teardownTask?.cancel()
        teardownTask = nil
        ensureContent()
        let wasVisible = panel.isVisible
        if !wasVisible {
            viewModel.environment.clipboard.poll()
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front == NSRunningApplication.current ? previousApp : front
            viewModel.prepareForShow()
            position()
            panel.alphaValue = 0
        }
        panel.makeKeyAndOrderFront(nil)
        if !wasVisible {
            animateIn()
        }
        focusContent()
    }

    func openWorkspace(_ id: String) {
        if !isVisible && id != "monitor" { show() }
        viewModel.openWorkspace(id)
    }

    private func animateIn() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { panel.alphaValue = 1; return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.11; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil); panel.alphaValue = 1
        viewModel.didHide(); scheduleTeardown()
    }

    private func scheduleTeardown() {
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
        let wasOpen = isVisible
        if !wasOpen { show() }
        viewModel.push(EditorScreen(editor: editor, closesLauncherOnExit: !wasOpen))
    }

    func dismiss(_ editor: HostedEditor) { viewModel.dismiss(editor) }

    func resize(to size: NSSize) {
        let old = panel.frame, visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? old
        let width = min(size.width, visible.width), height = min(size.height, visible.height)
        let origin = NSPoint(x: min(max(old.midX - width / 2, visible.minX), visible.maxX - width),
                             y: min(max(old.maxY - height, visible.minY), visible.maxY - height)).rounded()
        let frame = NSRect(origin: origin, size: NSSize(width: width, height: height))
        if viewModel.isEditing {
            panel.styleMask.insert(.resizable)
            panel.minSize = NSSize(width: min(960, width), height: min(480, height))
            panel.maxSize = NSSize(width: 10000, height: 10000)
            panel.contentMinSize = panel.minSize
            panel.contentMaxSize = panel.maxSize
        } else {
            panel.styleMask.remove(.resizable)
            panel.lockSize(frame.size)
        }
        guard !viewModel.isAtRoot, panel.isVisible, frame != old, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { panel.setFrame(frame, display: true); return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Self.resizeDuration; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    func focusContent() {
        if let editor = viewModel.currentScreen.hostedEditor { focus(editor, remainingAttempts: 8) }
        else if viewModel.currentScreen.moduleWorkspace != nil { panel.makeFirstResponder(nil) }
        else { focusSearchField() }
    }

    private func focus(_ editor: HostedEditor, remainingAttempts: Int) {
        if editor.isAttachedToWindow { editor.focus(); return }
        guard remainingAttempts > 0 else { return }
        MainThread.next { [weak self] in
            if let self, self.viewModel.currentScreen.hostedEditor === editor { self.focus(editor, remainingAttempts: remainingAttempts - 1) }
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
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { panel.center(); return }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = min(visible.maxY - size.height - 20, visible.minY + visible.height * 0.62 + Self.size.height / 2 - size.height)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(visible.minY, y).rounded()))
    }
}

private extension NSPoint {
    func rounded() -> NSPoint { NSPoint(x: x.rounded(), y: y.rounded()) }
}
