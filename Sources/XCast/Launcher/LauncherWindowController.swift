import AppKit
import SwiftUI

/// Owns the launcher panel and shows/hides it.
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

        let hosting = NSHostingView(rootView: LauncherView(viewModel: viewModel))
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
