import AppKit
import Darwin
import XCastKit

@MainActor
final class Switcher {
    let preferences: SwitcherPreferences
    let windows: WindowManager
    let livePreview: LivePreview
    let gate: TapGate

    private var panelStorage: SwitcherPanel?
    private var previewStorage: PreviewPanel?
    var panel: SwitcherPanel { panelStorage ?? { let p = makePanel(); panelStorage = p; return p }() }
    var preview: PreviewPanel { previewStorage ?? { let p = PreviewPanel(); previewStorage = p; return p }() }
    private(set) var isActive = false { didSet { gate.setActive(isActive) } }
    var shortcutIndex = 0
    var holdReleased = false
    var allItems: [Window] = []
    var items: [Window] = []
    var selected = 0
    var screen: NSScreen?
    var showWork: Task<Void, Never>?
    var cleanupWork: Task<Void, Never>?
    private var refreshWork: Task<Void, Never>?
    private var fadeGeneration = 0
    var uiVisible = false
    var search: String?
    var consumedKeyUps = Set<UInt16>()
    var outsideClickMonitor: Any?
    var fromGesture = false
    var renderedSignature: [Int] = []

    var prefs: SwitcherSettings { preferences.value }
    var shortcut: ShortcutConfig {
        let list = prefs.shortcuts
        return list.indices.contains(shortcutIndex) ? list[shortcutIndex] : (list.first ?? ShortcutConfig())
    }

    init(preferences: SwitcherPreferences, windows: WindowManager, livePreview: LivePreview, gate: TapGate) {
        self.preferences = preferences
        self.windows = windows
        self.livePreview = livePreview
        self.gate = gate
        windows.onChange = { [weak self] in self?.modelChanged() }
        livePreview.onFrame = { [weak self] surface, wid in
            guard let self, self.isActive, self.uiVisible else { return }
            self.preview.showLiveFrame(surface, windowId: wid)
        }
        windows.thumbnails.onThumbnail = { [weak self] wid in
            guard let self, self.isActive else { return }
            self.panelStorage?.updateThumbnail(for: wid)
            if self.prefs.previewSelectedWindow, self.items.indices.contains(self.selected), self.items[self.selected].windowId == wid {
                self.updatePreview()
            }
        }
    }

    private func makePanel() -> SwitcherPanel {
        let created = SwitcherPanel(preferences: preferences)
        created.onClick = { [weak self] i in self?.select(i); self?.focusSelected() }
        created.onHover = { [weak self] i in if let self, self.prefs.mouseHoverEnabled { self.select(i) } }
        created.onAction = { [weak self] i, action in
            guard let self, self.items.indices.contains(i) else { return }
            let w = self.items[i]
            switch action {
            case .close: w.close()
            case .minimize: w.toggleMinimize()
            case .fullscreen: w.toggleFullscreen()
            case .quit: w.quitApp()
            }
            self.scheduleRefresh()
        }
        return created
    }

    func handle(_ key: TapKey) -> Bool {
        let flags = NSEvent.ModifierFlags(cgFlags: key.flags)
        switch key.type {
        case .flagsChanged:
            if isActive && !holdReleased && !fromGesture && !shortcut.holdFlags.isEmpty && !flags.isSuperset(of: shortcut.holdFlags) {
                holdKeysReleased()
            }
            return false
        case .keyUp:
            return consumedKeyUps.remove(key.keyCode) != nil ? true : isActive
        case .keyDown:
            let consumed = isActive ? handleActiveKey(key, flags: flags) : handleIdleKey(keyCode: key.keyCode, flags: flags)
            if consumed { consumedKeyUps.insert(key.keyCode) }
            return consumed
        default: return false
        }
    }

    func start(shortcutIndex: Int, reverse: Bool, viaGesture: Bool = false) {
        cleanupWork?.cancel(); cleanupWork = nil
        let wasActive = isActive
        self.shortcutIndex = shortcutIndex
        fromGesture = viaGesture
        isActive = true
        holdReleased = shortcut.holdFlags.isEmpty
        search = nil
        windows.refreshForShow()
        screen = targetScreen()
        allItems = windows.list(for: shortcut, screen: screen)
        items = allItems
        let front = windows.frontmostWindow
        let firstIsCurrent = items.first.map { $0.windowId == front?.windowId || ($0.isWindowless && $0.app.pid == windows.frontPid && front == nil) } ?? false
        selected = reverse ? max(0, items.count - 1) : (firstIsCurrent && items.count > 1 ? 1 : 0)
        captureThumbnails()
        installOutsideClickMonitor()
        if wasActive && uiVisible { reloadPanel(); return }
        showWork?.cancel()
        let delay = prefs.apparitionDelayMs / 1000
        if delay <= 0 { showUI() } else { showWork = MainThread.after(delay) { [weak self] in self?.showUI() } }
    }

    func targetScreen() -> NSScreen? {
        switch prefs.showOnScreen {
        case .activeScreen: return Screens.withActiveWindow(of: windows)
        case .screenWithMouse: return Screens.withMouse
        case .screenWithMenuBar: return Screens.withMenuBar
        }
    }

    func showUI() {
        guard isActive else { return }
        showWork = nil
        fadeGeneration += 1
        uiVisible = true
        reloadPanel()
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0; panel.animator().alphaValue = 1 }
        panel.alphaValue = 1
        panel.resetMouseTracking()
        panel.orderFrontRegardless()
        updatePreview()
    }

    func signature() -> [Int] {
        var h = Hasher()
        h.combine(search)
        h.combine(screen.map(ObjectIdentifier.init))
        return items.map(\.renderHash) + [selected, h.finalize()]
    }

    func reloadPanel() {
        guard let screen = screen ?? NSScreen.main else { return }
        renderedSignature = signature()
        let hint: String? = prefs.showSearchHint && search == nil && prefs.searchKey.isSet ? "Press \(prefs.searchKey.display) to search" : nil
        panel.reload(windows: items, selected: selected, screen: screen, search: search, hint: hint)
    }

    func captureThumbnails() {
        guard prefs.style == .thumbnails || prefs.previewSelectedWindow else { return }
        let s = screen ?? NSScreen.main
        let vf = s?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size: SwitcherSize = prefs.style == .thumbnails && prefs.size != .auto ? prefs.size : .large
        let points = LayoutMetrics.make(style: .thumbnails, size: size, screen: vf).thumbHeight
        windows.thumbnails.capture(items, maxPixelHeight: (points * (s?.backingScaleFactor ?? 2)).rounded(.up))
    }

    func hide() {
        showWork?.cancel(); showWork = nil
        refreshWork?.cancel(); refreshWork = nil
        isActive = false; uiVisible = false; fromGesture = false; search = nil
        allItems = []; items = []; renderedSignature = []
        removeOutsideClickMonitor()
        previewStorage?.hide()
        livePreview.stop()
        if let panel = panelStorage, prefs.fadeOutAnimation && panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            fadeGeneration += 1
            let gen = fadeGeneration
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, !self.isActive, self.fadeGeneration == gen else { return }
                    panel.orderOut(nil); panel.alphaValue = 1; panel.clearItems()
                }
            })
        } else {
            panelStorage?.orderOut(nil)
            panelStorage?.clearItems()
        }
        cleanupWork?.cancel()
        cleanupWork = MainThread.after(10) { [weak self] in
            guard let self, !self.isActive else { return }
            self.cleanupWork = nil
            self.releaseMemory()
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    func releaseMemory() {
        guard !isActive else { return }
        panelStorage?.clearItems(); panelStorage = nil; previewStorage = nil
        ImageCache.purge()
        windows.nonWindows.removeAll()
        if !prefs.captureInBackground { windows.thumbnails.purgeCaches(includeMinimized: true) }
        for app in windows.apps.values { app.iconCache.removeAll() }
    }

    func cancel() { hide() }

    func holdKeysReleased() {
        switch shortcut.releaseAction {
        case .focusSelected: focusSelected()
        case .doNothing:
            holdReleased = true
            if !uiVisible { showWork?.cancel(); showUI() }
        }
    }

    func focusSelected() {
        guard isActive else { return }
        guard items.indices.contains(selected) else { hide(); return }
        let w = items[selected]
        hide()
        windows.markFocused(w)
        w.focus()
        guard !w.isWindowless, w.frame.width > 0, prefs.cursorFollowsFocus != .never else { return }
        if prefs.cursorFollowsFocus == .differentScreen, Screens.screen(forAXRect: w.frame) == Screens.withMouse { return }
        MainThread.after(0.05) { CGWarpMouseCursorPosition(CGPoint(x: w.frame.midX, y: w.frame.midY)) }
    }

    func cycle(_ step: Int) {
        guard !items.isEmpty else { return }
        select(((selected + step) % items.count + items.count) % items.count)
    }

    func select(_ i: Int) {
        guard items.indices.contains(i), i != selected || !uiVisible else { return }
        selected = i
        if uiVisible { panel.select(i) }
        if fromGesture && prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        updatePreview()
    }

    func updatePreview() {
        guard uiVisible, prefs.previewSelectedWindow, items.indices.contains(selected) else {
            preview.hide(); livePreview.stop(); return
        }
        let w = items[selected]
        preview.show(w, fadeIn: prefs.previewFadeIn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        livePreview.show(w)
    }

    func act(_ f: (Window) -> Void) {
        guard items.indices.contains(selected) else { return }
        f(items[selected])
        scheduleRefresh()
    }

    func scheduleRefresh() {
        refreshWork?.cancel()
        refreshWork = Task { [weak self] in
            for pause in [0.3, 0.7] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let self, self.isActive else { return }
                self.windows.refreshForShow()
            }
        }
    }

    func applySearch() {
        let currentId = items.indices.contains(selected) ? items[selected].id : nil
        if let q = search, !q.isEmpty {
            let scored = allItems.compactMap { w -> (Window, Int)? in
                let s = max(Self.fuzzyScore(q, w.displayTitle(.appNameAndWindowTitle)), Self.fuzzyScore(q, w.app.name))
                return s > 0 ? (w, s) : nil
            }
            items = scored.enumerated().sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }.map(\.element.0)
            selected = 0
        } else {
            items = allItems
            selected = currentId.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
        }
        if uiVisible { reloadPanel() } else { showWork?.cancel(); showUI() }
        updatePreview()
    }

    nonisolated static func fuzzyScore(_ query: String, _ text: String) -> Int {
        let q = Array(query.lowercased().filter { !$0.isWhitespace })
        let t = Array(text.lowercased())
        guard !q.isEmpty else { return 1 }
        if text.lowercased().contains(query.lowercased()) { return 1000 - t.count }
        var qi = 0, score = 0, run = 0
        for (i, c) in t.enumerated() where qi < q.count {
            if c == q[qi] {
                run += 1
                score += 10 + run * 5 + ((i == 0 || !t[i - 1].isLetter) ? 15 : 0)
                qi += 1
            } else { run = 0 }
        }
        return qi == q.count ? score : 0
    }

    func modelChanged() {
        guard isActive else { return }
        let currentId = items.indices.contains(selected) ? items[selected].id : nil
        let previousCount = items.count
        allItems = windows.list(for: shortcut, screen: screen)
        if let q = search, !q.isEmpty { applySearch(); return }
        items = allItems
        selected = currentId.flatMap { id in items.firstIndex { $0.id == id } } ?? min(selected, max(0, items.count - 1))
        if uiVisible && signature() != renderedSignature { reloadPanel() }
        if items.count > previousCount { captureThumbnails() }
        updatePreview()
    }

    func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.isActive, !NSMouseInRect(NSEvent.mouseLocation, self.panel.frame, false) else { return }
            self.cancel()
        }
    }

    func removeOutsideClickMonitor() {
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        outsideClickMonitor = nil
    }

    func gestureBegan(forward: Bool) {
        if isActive { cycle(forward ? 1 : -1); return }
        start(shortcutIndex: 0, reverse: !forward, viaGesture: true)
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    func gestureStep(forward: Bool) { if isActive { cycle(forward ? 1 : -1) } }

    func gestureEnded() {
        guard isActive, fromGesture else { return }
        if shortcut.releaseAction == .focusSelected { focusSelected() } else { holdReleased = true }
    }

    func showFromMenu() { start(shortcutIndex: 0, reverse: false); holdReleased = true }
}
