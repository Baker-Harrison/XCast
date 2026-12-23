import AppKit
import XCastKit

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private var statuses: [String: MenuBarStatus] = [:]
    private var shown: MenuBarStatus?
    private var userWantsIcon = true
    private(set) var visibleStatusID: String?
    private var occlusionObserver: NSObjectProtocol?
    private let menu = NSMenu()
    var populate: (NSMenu) -> Void = { _ in }

    override init() { super.init(); menu.delegate = self; menu.autoenablesItems = false }
    func setUserWantsIcon(_ visible: Bool) { userWantsIcon = visible; render(force: true) }
    func set(_ status: MenuBarStatus?, for moduleID: String) { if statuses[moduleID] != status { statuses[moduleID] = status; render(force: false) } }
    func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); populate(menu) }

    static func populate(_ menu: NSMenu, shortcut: HotKeyCombo, open: @escaping @MainActor () -> Void,
                         allTools: @escaping @MainActor () -> Void, settings: @escaping @MainActor () -> Void) {
        let launcher = menu.addAction("Open XCast", symbol: "command", action: open)
        launcher.toolTip = shortcut.displayString
        if let key = KeyNames.character(for: Int(shortcut.keyCode), asciiLayout: true), key.count == 1 {
            launcher.keyEquivalent = key.lowercased()
            launcher.keyEquivalentModifierMask = shortcut.modifierFlags
        }
        menu.addAction("All Tools", symbol: "square.grid.2x2", action: allTools)
        menu.addItem(.separator())
        menu.addAction("Settings…", symbol: "gearshape", key: ",", action: settings)
        menu.addAction("Quit XCast", symbol: "power", key: "q") { NSApp.terminate(nil) }
    }

    private func updateVisibleStatus() {
        let onScreen = item.map { $0.button?.window?.occlusionState.contains(.visible) ?? true } ?? false
        let id = onScreen ? statuses.max { $0.value.importance < $1.value.importance }?.key : nil
        guard id != visibleStatusID else { return }
        visibleStatusID = id
        NotificationCenter.default.post(name: .xcastMenuBarVisibilityChanged, object: nil)
    }

    private func render(force: Bool) {
        defer { updateVisibleStatus() }
        let top = statuses.values.max { $0.importance < $1.importance }
        guard userWantsIcon || (top.map { $0.importance >= .timer } ?? false) else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
            item = nil; occlusionObserver = nil; shown = nil; return
        }
        let item = ensureItem()
        if !force, top == shown { return }
        shown = top
        guard let button = item.button else { return }
        if let custom = top?.image {
            button.image = custom
        } else {
            let img = NSImage(systemSymbolName: top?.symbol ?? "command.square", accessibilityDescription: "XCast")
            img?.isTemplate = top?.importance != .recording
            if top?.importance == .recording, let tinted = img?.withSymbolConfiguration(.init(paletteColors: [.systemRed])) {
                tinted.isTemplate = false; button.image = tinted
            } else { button.image = img }
        }
        let title = top?.text.map { " " + $0 } ?? ""
        if button.title != title { button.title = title }
        item.length = title.isEmpty && top?.image == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength
    }

    private func ensureItem() -> NSStatusItem {
        if let item { return item }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "xcast.main"
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.setAccessibilityLabel("XCast")
        item.menu = menu; self.item = item; shown = nil
        if let window = item.button?.window {
            occlusionObserver = MainThread.observe(NSWindow.didChangeOcclusionStateNotification, object: window) { [weak self] in self?.updateVisibleStatus() }
        }
        return item
    }
}
