import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastCore
import XCastKit

@MainActor
extension LauncherViewModel {
    func close() {
        controller?.hide()
    }

    func closeWithHUD(_ message: String, symbol: String = "checkmark.circle.fill") {
        close()
        HUD.show(message, symbol: symbol)
    }

    func showToast(_ message: String, style: Toast.Style = .success) {
        toastTask?.cancel()
        toast = Toast(message: message, style: style)
        toastTask = MainThread.after(2.5) { [weak self] in self?.toast = nil }
    }

    func copy(_ text: String, message: String = "Copied to Clipboard") {
        PasteService.copy(text)
        closeWithHUD(message)
    }

    func paste(_ text: String, cursorOffsetFromEnd: Int? = nil) {
        let target = previousApp
        close()
        if !PasteService.paste(text, into: target, context: environment.context, cursorOffsetFromEnd: cursorOffsetFromEnd) {
            HUD.show("Copied – grant Accessibility access to paste", symbol: "exclamationmark.triangle.fill")
        }
    }

    func copy(_ image: NSImage) {
        PasteService.copy(image)
        closeWithHUD("Copied to Clipboard")
    }

    func paste(_ image: NSImage) {
        let target = previousApp
        close()
        if !PasteService.paste(image, into: target, context: environment.context) {
            HUD.show("Copied – grant Accessibility access to paste", symbol: "exclamationmark.triangle.fill")
        }
    }

    func open(_ url: URL) {
        close()
        NSWorkspace.shared.open(url)
    }

    func openSettings(_ tab: SettingsTab? = nil, selecting itemID: UUID? = nil) {
        close()
        environment.openSettings(tab, itemID)
    }
}
