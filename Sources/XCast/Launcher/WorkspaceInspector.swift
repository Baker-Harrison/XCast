import AppKit
import SwiftUI
import XCastKit

@MainActor
final class WorkspaceInspector: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var workspace: ModuleWorkspace?

    func present(_ workspace: ModuleWorkspace, settings: @escaping @MainActor () -> Void) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 944, height: 632),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        self.window = window
        self.workspace = workspace
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = workspace.title
        window.contentMinSize = CGSize(width: 780, height: 480)
        let view = workspace.makeView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LauncherBackdrop())
            .background {
                Button("Settings", action: settings).keyboardShortcut(",", modifiers: .command).hidden()
            }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        window.center()
        window.setFrameAutosaveName("XCast.Inspector." + workspace.id)
        workspace.onAppear?()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        workspace?.onDisappear?()
        window?.contentView = nil
        window?.delegate = nil
        workspace = nil
        window = nil
    }
}
