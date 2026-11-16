import AppKit
import UniformTypeIdentifiers
import XCastCore

/// Reusable actions.
@MainActor
enum CommonActions {
    static func copy(_ text: String, title: String = "Copy to Clipboard", shortcut: KeyShortcut? = .commandShift("c")) -> ItemAction {
        ItemAction(title, symbol: "doc.on.doc", shortcut: shortcut) { vm in vm.copy(text) }
    }

    static func paste(_ text: String, title: String = "Paste to Active App") -> ItemAction {
        ItemAction(title, symbol: "doc.on.clipboard") { vm in vm.paste(text) }
    }

    static func open(_ url: URL, title: String = "Open") -> ItemAction {
        ItemAction(title, symbol: "arrow.up.forward.app") { vm in vm.open(url) }
    }

    static func revealInFinder(_ path: String) -> ItemAction {
        ItemAction("Show in Finder", symbol: "folder", shortcut: .commandShift("f")) { vm in
            vm.close()
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    static func copyPath(_ path: String) -> ItemAction {
        ItemAction("Copy Path", symbol: "link", shortcut: .commandShift(".")) { vm in
            vm.copy(path, message: "Copied Path")
        }
    }

    static func openWith(_ path: String) -> ItemAction {
        ItemAction("Open With…", symbol: "square.and.arrow.up", shortcut: .commandShift("o")) { vm in
            vm.close()
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            panel.prompt = "Open"
            NSApp.activate(ignoringOtherApps: true)
            if panel.runModal() == .OK, let app = panel.url {
                NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: app,
                                        configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    static func quickLook(_ path: String) -> ItemAction {
        ItemAction("Quick Look", symbol: "eye", shortcut: .command("y")) { vm in
            vm.close()
            ProcessRunner.run(["/usr/bin/qlmanage", "-p", path]) { _ in }
        }
    }
}
