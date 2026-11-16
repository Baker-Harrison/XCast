import AppKit
import SwiftUI

/// The launcher's SwiftUI content. A hosting view lets a mouse-down move a window that is
/// "movable by background", so pressing and moving on a row slid the whole launcher and
/// dragging a capture out was impossible. Mouse-downs go to the content instead.
final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Owns the launcher panel and shows/hides it.
@MainActor
final class LauncherWindowController: NSObject {
    static let size = NSSize(width: 750, height: 474)

    let panel: LauncherPanel
    let viewModel: LauncherViewModel
    /// The app that was frontmost when the launcher opened.
    private(set) var previousApp: NSRunningApplication?

    init(environment: AppEnvironment) {
        panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: LauncherWindowController.size))
        viewModel = LauncherViewModel(environment: environment)
        super.init()
        viewModel.controller = self

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: LauncherWindowController.size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]

        let hosting = LauncherHostingView(rootView: LauncherView(viewModel: viewModel))
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        panel.contentView = effect

        panel.keyDownHandler = { [weak self] event in
            self?.viewModel.handleKeyDown(event) ?? false
        }
        panel.onResignKey = { [weak self] in
            self?.hide()
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        if !panel.isVisible {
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
    }

    /// True when text in the search field is selected (so ⌘C should copy it).
    var searchFieldHasSelection: Bool {
        guard let field = panel.contentView?.firstDescendant(ofType: SearchTextField.self),
              let editor = field.currentEditor() else { return false }
        return editor.selectedRange.length > 0
    }

    func focusSearchField() {
        DispatchQueue.main.async { [weak self] in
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
        // Slightly above centre, like other launchers.
        let y = min(visible.maxY - size.height - 20, visible.minY + visible.height * 0.62 - size.height / 2)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(visible.minY, y).rounded()))
    }
}
