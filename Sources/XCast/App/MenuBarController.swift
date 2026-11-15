import AppKit
import XCastKit

/// XCast's one menu bar item. Modules don't get their own: they publish a live status
/// (recording, focus countdown, keep-awake) and the most important one replaces XCast's icon.
/// The menu is built each time it opens, so it never goes stale and costs nothing while closed.
final class MenuBarController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private var statuses: [String: MenuBarStatus] = [:]
    private var shown: MenuBarStatus?
    private var userWantsIcon = true
    /// The module whose status is on screen, if any; see `XCastHost.isMenuBarStatusVisible`.
    private(set) var visibleStatusID: String?
    private var occlusionObserver: NSObjectProtocol?
    private let menu = NSMenu()
    /// Fills the menu right before it opens.
    var populate: (NSMenu) -> Void = { _ in }

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    /// The "Show menu bar icon" setting. A running recording or timer still shows,
    /// since otherwise there'd be no way to see or stop it.
    func setUserWantsIcon(_ visible: Bool) {
        userWantsIcon = visible
        render(force: true)
    }

    func set(_ status: MenuBarStatus?, for moduleID: String) {
        if statuses[moduleID] == status { return }
        statuses[moduleID] = status
        render(force: false)
    }

    private var topStatus: MenuBarStatus? {
        statuses.values.max { $0.importance < $1.importance }
    }

    private func updateVisibleStatus() {
        let onScreen = item.map { $0.button?.window?.occlusionState.contains(.visible) ?? true } ?? false
        let id = onScreen ? statuses.max { $0.value.importance < $1.value.importance }?.key : nil
        guard id != visibleStatusID else { return }
        visibleStatusID = id
        NotificationCenter.default.post(name: XCastHost.menuBarVisibilityChanged, object: nil)
    }

    private func render(force: Bool) {
        defer { updateVisibleStatus() }
        let top = topStatus
        let visible = userWantsIcon || (top.map { $0.importance >= .timer } ?? false)
        guard visible else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
            occlusionObserver = nil
            shown = nil
            return
        }
        let item = ensureItem()
        if !force, top == shown { return }
        shown = top
        guard let button = item.button else { return }
        if let custom = top?.image {
            button.image = custom
        } else {
            setSymbol(top, on: button)
        }
        let title = top?.text.map { " " + $0 } ?? ""
        if button.title != title { button.title = title }
        item.length = title.isEmpty && top?.image == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength
    }

    private func setSymbol(_ top: MenuBarStatus?, on button: NSStatusBarButton) {
        let symbol = top?.symbol ?? "command.square"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "XCast")
        image?.isTemplate = top?.importance != .recording
        if top?.importance == .recording,
           let tinted = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed])) {
            tinted.isTemplate = false
            button.image = tinted
        } else {
            button.image = image
        }
    }

    private func ensureItem() -> NSStatusItem {
        if let item { return item }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "xcast.main"
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.setAccessibilityLabel("XCast")
        item.menu = menu
        self.item = item
        shown = nil
        if let window = item.button?.window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                self?.updateVisibleStatus()
            }
        }
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        populate(menu)
    }
}
