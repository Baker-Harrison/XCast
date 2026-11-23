import AppKit
import ApplicationServices
import Combine
import SwiftUI
import XCastCore
import XCastKit

@MainActor
public final class WindowsModule: XCastModule {
    public let id = "windows"
    public let name = "Window Snapping"
    public let summary = "Snap windows by dragging them to screen edges, with a shortcut for every layout and a menu on the green button."
    public let symbol = "rectangle.split.2x2.fill"
    public let color = Color.cyan

    let context: ModuleContext
    let store: Store
    let engine: WindowEngine
    let hotKeys: HotKeyCenter
    let dragSnapper: DragSnapper
    let greenButton: GreenButtonMenu
    let cloudSync: CloudSync
    private var menu: MenuController?
    private var cancellables = Set<AnyCancellable>()

    public convenience init(context: ModuleContext) {
        self.init(context: context, store: Store(preferences: context.preferences))
    }

    init(context: ModuleContext, store: Store) {
        self.context = context
        self.store = store
        engine = WindowEngine(store: store, context: context)
        hotKeys = HotKeyCenter(store: store, engine: engine, context: context)
        dragSnapper = DragSnapper(store: store, engine: engine, context: context)
        greenButton = GreenButtonMenu(store: store, engine: engine, context: context)
        cloudSync = CloudSync(store: store)
    }

    var isStarted: Bool { menu != nil }

    public func start() {
        guard menu == nil else { return }
        menu = MenuController(store: store, engine: engine, context: context, moduleID: id)
        hotKeys.reload()
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)
        store.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.hotKeys.reload() }
            .store(in: &cancellables)
        dragSnapper.start()
        greenButton.start()
        cloudSync.start()
    }

    public func stop() {
        guard menu != nil else { return }
        cancellables.removeAll()
        hotKeys.stop()
        dragSnapper.stop()
        greenButton.stop()
        cloudSync.stop()
        engine.stopFloating()
        menu = nil
    }

    public func workspace() -> ModuleWorkspace? {
        ModuleWorkspace(
            id: id,
            title: "Window Snapping",
            symbol: symbol,
            tint: XCastAccent.windows,
            subtitle: "Click any layout to snap the active window",
            footerHints: [
                HostedEditor.FooterHint(keys: "⌘,", label: "Shortcuts & Grid")
            ],
            makeView: { [self] in AnyView(WindowsWorkspaceView(module: self)) }
        )
    }

    public func menuItems() -> [NSMenuItem] {
        guard let menu else { return [] }
        return [menu.makeMenuItem()]
    }

    public func settingsView() -> AnyView? {
        AnyView(WindowsSettingsView(store: store, sync: cloudSync, hotKeys: hotKeys))
    }

    public var permissions: [ModulePermission] {
        [ModulePermission(.accessibility, reason: "Move and resize windows, snap the ones you drag to screen edges, and show the green button menu.")]
    }
}
