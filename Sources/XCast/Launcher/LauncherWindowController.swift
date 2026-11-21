import AppKit
import Darwin
import SwiftUI
import XCastKit

final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
final class LauncherWindowController: NSObject {
    static let size = NSSize(width: 750, height: 474)
    static let resizeDuration: TimeInterval = 0.15
    static let teardownDelay: TimeInterval = 15

    let panel: LauncherPanel
    let viewModel: LauncherViewModel
    private(set) var previousApp: NSRunningApplication?
    private var teardownTask: Task<Void, Never>?
    private var hasInstalledContent = false

    init(environment: AppEnvironment) {
        panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: LauncherWindowController.size))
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
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]

        let hosting = LauncherHostingView(rootView: LauncherView(viewModel: viewModel))
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        panel.contentView = effect
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        teardownTask?.cancel()
        teardownTask = nil
        ensureContent()
        if !panel.isVisible {
            viewModel.environment.clipboard.poll()
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front == NSRunningApplication.current ? previousApp : front
            viewModel.prepareForShow()
            position()
        }
        panel.makeKeyAndOrderFront(nil)
        focusSearchField()
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        viewModel.didHide()
        scheduleTeardown()
    }

    private func scheduleTeardown() {
        teardownTask?.cancel()
        teardownTask = MainThread.after(Self.teardownDelay) { [weak self] in
            guard let self, !self.panel.isVisible else { return }
            self.teardownTask = nil
            self.hasInstalledContent = false
            self.panel.contentView = nil
            IconCache.purge()
            FilePreviewCache.purge()
            self.viewModel.environment.modules.releaseMemory()
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    var searchFieldHasSelection: Bool {
        guard let field = panel.contentView?.firstDescendant(ofType: SearchTextField.self),
            let editor = field.currentEditor() else { return false }
        return editor.selectedRange.length > 0
    }

    func present(_ editor: HostedEditor) {
        let launcherWasOpen = isVisible
        if !launcherWasOpen { show() }
        viewModel.push(EditorScreen(editor: editor, closesLauncherOnExit: !launcherWasOpen))
    }

    func dismiss(_ editor: HostedEditor) {
        viewModel.dismiss(editor)
    }

    func resize(to size: NSSize) {
        let old = panel.frame
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? old
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        var origin = NSPoint(x: old.midX - width / 2, y: old.maxY - height)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - height)
        let frame = NSRect(origin: origin.rounded(), size: NSSize(width: width, height: height))
        guard panel.isVisible, frame != old else {
            panel.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = LauncherWindowController.resizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }
    }

    func focusContent() {
        guard let editor = viewModel.currentScreen.hostedEditor else {
            focusSearchField()
            return
        }
        focus(editor, remainingAttempts: 8)
    }

    private func focus(_ editor: HostedEditor, remainingAttempts: Int) {
        if editor.isAttachedToWindow {
            editor.focus()
            return
        }
        guard remainingAttempts > 0 else { return }
        MainThread.next { [weak self] in
            guard let self, self.viewModel.currentScreen.hostedEditor === editor else { return }
            self.focus(editor, remainingAttempts: remainingAttempts - 1)
        }
    }

    func focusSearchField() {
        MainThread.next { [weak self] in
            guard let self, let field = self.panel.contentView?.firstDescendant(ofType: SearchTextField.self) else { return }
            self.panel.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.count, length: 0)
        }
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { panel.center(); return }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = min(visible.maxY - size.height - 20, visible.minY + visible.height * 0.62 - size.height / 2)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(visible.minY, y).rounded()))
    }
}

private extension NSPoint {
    func rounded() -> NSPoint { NSPoint(x: x.rounded(), y: y.rounded()) }
}
