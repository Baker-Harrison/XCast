import AppKit

/// Owns the switcher state machine: triggering, cycling, searching, focusing and window actions.
@MainActor
final class Switcher {
    static let shared = Switcher()

    private let panel = SwitcherPanel()
    private let preview = PreviewPanel()
    private(set) var isActive = false { didSet { EventTaps.gate.setActive(isActive) } }
    private var shortcutIndex = 0
    private var holdReleased = false
    private var allItems: [Window] = []
    private var items: [Window] = []
    private var selected = 0
    private var screen: NSScreen?
    private var showWork: DispatchWorkItem?
    private var uiVisible = false
    private var search: String? // nil = not searching
    private var consumedKeyUps = Set<UInt16>()
    private var outsideClickMonitor: Any?
    private var fromGesture = false

    private var prefs: Settings { Preferences.shared.s }
    private var shortcut: ShortcutConfig {
        let list = prefs.shortcuts
        return list.indices.contains(shortcutIndex) ? list[shortcutIndex] : (list.first ?? ShortcutConfig())
    }

    init() {
        panel.onClick = { [weak self] i in self?.select(i); self?.focusSelected() }
        panel.onHover = { [weak self] i in
            guard let self, self.prefs.mouseHoverEnabled else { return }
            self.select(i)
        }
        panel.onAction = { [weak self] i, action in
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
        WindowManager.shared.onChange = { [weak self] in self?.modelChanged() }
        LivePreview.shared.onFrame = { [weak self] surface, wid in
            guard let self, self.isActive, self.uiVisible else { return }
            self.preview.showLiveFrame(surface, windowId: wid)
        }
        ThumbnailService.shared.onThumbnail = { [weak self] wid in
            guard let self, self.isActive else { return }
            self.panel.updateThumbnail(for: wid)
            if self.prefs.previewSelectedWindow, self.items.indices.contains(self.selected), self.items[self.selected].windowId == wid {
                self.updatePreview()
            }
        }
    }

    // MARK: Keyboard

    /// Returns true when the event should be swallowed.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = NSEvent.ModifierFlags(cgFlags: event.flags)
        switch type {
        case .flagsChanged:
            if isActive && !holdReleased && !fromGesture {
                let hold = shortcut.holdFlags
                if !hold.isEmpty && !flags.isSuperset(of: hold) { holdKeysReleased() }
            }
            return false
        case .keyUp:
            if consumedKeyUps.remove(keyCode) != nil { return true }
            return isActive
        case .keyDown:
            let consumed = isActive ? handleActiveKey(keyCode: keyCode, flags: flags, event: event) : handleIdleKey(keyCode: keyCode, flags: flags)
            if consumed { consumedKeyUps.insert(keyCode) }
            return consumed
        default:
            return false
        }
    }

    private static func normalize(_ flags: NSEvent.ModifierFlags, keyCode: UInt16) -> NSEvent.ModifierFlags {
        var f = flags.intersection(KeyCombo.relevantModifiers)
        // Arrow/function keys carry the fn flag implicitly.
        if KeyCombo.specialKeys[Int(keyCode)] != nil && keyCode != KeyCode.tab && keyCode != KeyCode.space && keyCode != KeyCode.escape { f.remove(.function) }
        return f
    }

    private func handleIdleKey(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        let f = Self.normalize(flags, keyCode: keyCode)
        for (i, sc) in prefs.shortcuts.enumerated() where sc.enabled && sc.nextKey.isSet && sc.nextKey.keyCode == keyCode {
            let base = sc.holdFlags.union(sc.nextKey.flags)
            let isNext = f == base
            let isPrev = !prefs.previousFlags.isEmpty && f == base.union(prefs.previousFlags) && !base.isSuperset(of: prefs.previousFlags)
            guard isNext || isPrev else { continue }
            if shouldIgnoreShortcutsForFrontmostApp() { return false }
            start(shortcutIndex: i, reverse: isPrev)
            return true
        }
        return false
    }

    private func matches(_ combo: KeyCombo, keyCode: UInt16, extra: NSEvent.ModifierFlags) -> Bool {
        combo.isSet && combo.keyCode == keyCode && extra == combo.flags
    }

    private func handleActiveKey(keyCode: UInt16, flags: NSEvent.ModifierFlags, event: CGEvent) -> Bool {
        let f = Self.normalize(flags, keyCode: keyCode)
        let sc = shortcut
        let extra = holdReleased ? f : f.subtracting(sc.holdFlags)
        let prevFlags = prefs.previousFlags

        // Cycling with the shortcut's own key (with or without the "previous" modifier).
        if keyCode == sc.nextKey.keyCode && sc.nextKey.isSet {
            let rest = extra.subtracting(sc.nextKey.flags)
            if !prevFlags.isEmpty && rest == prevFlags { cycle(-1) } else { cycle(1) }
            return true
        }
        // Another shortcut's key: switch to that shortcut's window list.
        for (i, other) in prefs.shortcuts.enumerated() where i != shortcutIndex && other.enabled && other.nextKey.keyCode == keyCode {
            if f == other.holdFlags.union(other.nextKey.flags) {
                start(shortcutIndex: i, reverse: false)
                return true
            }
        }

        if keyCode == KeyCode.returnKey || keyCode == KeyCode.enter { focusSelected(); return true }

        if search != nil {
            if matches(prefs.cancelKey, keyCode: keyCode, extra: extra) || keyCode == KeyCode.escape {
                if search?.isEmpty == false { search = ""; applySearch() } else { search = nil; applySearch() }
                return true
            }
            if keyCode == KeyCode.delete {
                if var s = search, !s.isEmpty { s.removeLast(); search = s; applySearch() }
                return true
            }
            if handleArrows(keyCode) { return true }
            if let chars = NSEvent(cgEvent: event)?.charactersIgnoringModifiers, !chars.isEmpty,
               chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                search = (search ?? "") + chars
                applySearch()
            }
            return true
        }

        if matches(prefs.cancelKey, keyCode: keyCode, extra: extra) { cancel(); return true }
        if matches(prefs.focusKey, keyCode: keyCode, extra: extra) { focusSelected(); return true }
        if handleArrows(keyCode) { return true }
        if prefs.vimKeysEnabled && extra.isEmpty {
            switch keyCode {
            case KeyCode.h: cycle(-1); return true
            case KeyCode.l: cycle(1); return true
            case KeyCode.k: moveVertical(.up); return true
            case KeyCode.j: moveVertical(.down); return true
            default: break
            }
        }
        if matches(prefs.searchKey, keyCode: keyCode, extra: extra) { search = ""; applySearch(); return true }
        if matches(prefs.closeKey, keyCode: keyCode, extra: extra) { act { $0.close() }; return true }
        if matches(prefs.minimizeKey, keyCode: keyCode, extra: extra) { act { $0.toggleMinimize() }; return true }
        if matches(prefs.fullscreenKey, keyCode: keyCode, extra: extra) { act { $0.toggleFullscreen() }; return true }
        if matches(prefs.hideKey, keyCode: keyCode, extra: extra) { act { $0.toggleHideApp() }; return true }
        if matches(prefs.quitKey, keyCode: keyCode, extra: extra) { act { $0.quitApp() }; return true }
        return true
    }

    private func handleArrows(_ keyCode: UInt16) -> Bool {
        guard prefs.arrowKeysEnabled else { return false }
        switch keyCode {
        case KeyCode.left: cycle(-1)
        case KeyCode.right: cycle(1)
        case KeyCode.up: moveVertical(.up)
        case KeyCode.down: moveVertical(.down)
        default: return false
        }
        return true
    }

    private func moveVertical(_ d: SwitcherPanel.Direction) {
        if !uiVisible || panel.isSingleColumn { cycle(d == .up ? -1 : 1); return }
        select(panel.index(from: selected, direction: d))
    }

    private func shouldIgnoreShortcutsForFrontmostApp() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let focused = WindowManager.shared.frontmostWindow
        return prefs.exceptions.contains { rule in
            guard rule.matches(bundleId: front.bundleIdentifier, title: focused?.title) else { return false }
            switch rule.ignoreShortcuts {
            case .never: return false
            case .always: return true
            case .whenFullscreen: return focused?.isFullscreen ?? (front.processIdentifier == focused?.app.pid)
            }
        }
    }

    // MARK: Lifecycle

    func start(shortcutIndex: Int, reverse: Bool, viaGesture: Bool = false) {
        let wasActive = isActive
        self.shortcutIndex = shortcutIndex
        fromGesture = viaGesture
        isActive = true
        holdReleased = shortcut.holdFlags.isEmpty
        search = nil
        WindowManager.shared.refreshForShow()
        screen = targetScreen()
        allItems = WindowManager.shared.list(for: shortcut, screen: screen)
        items = allItems
        let front = WindowManager.shared.frontmostWindow
        let frontPid = WindowManager.shared.frontPid
        let firstIsCurrent = items.first.map { $0.windowId == front?.windowId || ($0.isWindowless && $0.app.pid == frontPid && front == nil) } ?? false
        if reverse {
            selected = max(0, items.count - 1)
        } else {
            selected = firstIsCurrent && items.count > 1 ? 1 : 0
        }
        captureThumbnails()
        installOutsideClickMonitor()
        if wasActive && uiVisible {
            reloadPanel()
            return
        }
        showWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.showUI() }
        showWork = work
        let delay = prefs.apparitionDelayMs / 1000
        if delay <= 0 { showUI() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }

    private func targetScreen() -> NSScreen? {
        switch prefs.showOnScreen {
        case .activeScreen: return Screens.withActiveWindow
        case .screenWithMouse: return Screens.withMouse
        case .screenWithMenuBar: return Screens.withMenuBar
        }
    }

    private func showUI() {
        guard isActive else { return }
        showWork = nil
        uiVisible = true
        reloadPanel()
        panel.alphaValue = 1
        panel.resetMouseTracking()
        panel.orderFrontRegardless()
        updatePreview()
    }

    /// What the panel currently displays; lets model updates that don't change anything visible skip a rebuild.
    private var renderedSignature: [Int] = []

    private func signature() -> [Int] {
        var sig = items.map(\.renderHash)
        sig.append(selected)
        var h = Hasher()
        h.combine(search)
        h.combine(screen.map(ObjectIdentifier.init))
        sig.append(h.finalize())
        return sig
    }

    private func reloadPanel() {
        guard let screen = screen ?? NSScreen.main else { return }
        renderedSignature = signature()
        let hint: String? = prefs.showSearchHint && search == nil && prefs.searchKey.isSet
            ? "Press \(prefs.searchKey.display) to search" : nil
        panel.reload(windows: items, selected: selected, screen: screen, search: search, hint: hint)
    }

    private func captureThumbnails() {
        guard prefs.style == .thumbnails || prefs.previewSelectedWindow else { return }
        // Capture at the size the grid draws (the live preview streams full-size frames separately).
        let s = screen ?? NSScreen.main
        let vf = s?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size: SwitcherSize = prefs.style == .thumbnails && prefs.size != .auto ? prefs.size : .large
        let points = LayoutMetrics.make(style: .thumbnails, size: size, screen: vf).thumbHeight
        ThumbnailService.shared.capture(items, maxPixelHeight: (points * (s?.backingScaleFactor ?? 2)).rounded(.up))
    }

    private func hide() {
        showWork?.cancel()
        showWork = nil
        isActive = false
        uiVisible = false
        fromGesture = false
        search = nil
        removeOutsideClickMonitor()
        preview.hide()
        LivePreview.shared.stop()
        if prefs.fadeOutAnimation && panel.isVisible {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isActive else { return }
                    self.panel.orderOut(nil)
                    self.panel.alphaValue = 1
                }
            })
        } else {
            panel.orderOut(nil)
        }
    }

    func cancel() { hide() }

    private func holdKeysReleased() {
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
        WindowManager.shared.markFocused(w)
        w.focus()
        moveCursorIfNeeded(to: w)
    }

    private func moveCursorIfNeeded(to w: Window) {
        guard !w.isWindowless, w.frame.width > 0 else { return }
        let mode = prefs.cursorFollowsFocus
        if mode == .never { return }
        if mode == .differentScreen, let s = Screens.screen(forAXRect: w.frame), s == Screens.withMouse { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            CGWarpMouseCursorPosition(CGPoint(x: w.frame.midX, y: w.frame.midY))
        }
    }

    // MARK: Selection

    private func cycle(_ step: Int) {
        guard !items.isEmpty else { return }
        select(((selected + step) % items.count + items.count) % items.count)
    }

    private func select(_ i: Int) {
        guard items.indices.contains(i), i != selected || !uiVisible else { return }
        selected = i
        if uiVisible { panel.select(i) }
        if fromGesture && prefs.hapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        updatePreview()
    }

    private func updatePreview() {
        guard uiVisible, prefs.previewSelectedWindow, items.indices.contains(selected) else {
            preview.hide()
            LivePreview.shared.stop()
            return
        }
        let w = items[selected]
        preview.show(w, fadeIn: prefs.previewFadeIn)
        LivePreview.shared.show(w)
    }

    private func act(_ f: (Window) -> Void) {
        guard items.indices.contains(selected) else { return }
        f(items[selected])
        scheduleRefresh()
    }

    private func scheduleRefresh() {
        for delay in [0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isActive else { return }
                WindowManager.shared.refreshForShow()
            }
        }
    }

    // MARK: Search

    private func applySearch() {
        let currentId = items.indices.contains(selected) ? items[selected].id : nil
        if let q = search, !q.isEmpty {
            let scored = allItems.compactMap { w -> (Window, Int)? in
                let s = max(Self.fuzzyScore(q, w.displayTitle(.appNameAndWindowTitle)), Self.fuzzyScore(q, w.app.name))
                return s > 0 ? (w, s) : nil
            }
            items = scored.enumerated().sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }.map { $0.element.0 }
            selected = 0
        } else {
            items = allItems
            selected = currentId.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
        }
        if uiVisible { reloadPanel() } else { showWork?.cancel(); showUI() }
        updatePreview()
    }

    /// Simple fuzzy matcher: subsequence match, rewarding contiguous runs and word starts.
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
            } else {
                run = 0
            }
        }
        return qi == q.count ? score : 0
    }

    // MARK: Model updates

    private func modelChanged() {
        guard isActive else { return }
        let currentId = items.indices.contains(selected) ? items[selected].id : nil
        let previousCount = items.count
        allItems = WindowManager.shared.list(for: shortcut, screen: screen)
        if let q = search, !q.isEmpty { applySearch(); return }
        items = allItems
        if let id = currentId, let idx = items.firstIndex(where: { $0.id == id }) {
            selected = idx
        } else {
            selected = min(selected, max(0, items.count - 1))
        }
        if uiVisible && signature() != renderedSignature { reloadPanel() }
        if items.count > previousCount { captureThumbnails() }
        updatePreview()
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                if !NSMouseInRect(NSEvent.mouseLocation, self.panel.frame, false) { self.cancel() }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        outsideClickMonitor = nil
    }

    // MARK: Gestures

    func gestureBegan(forward: Bool) {
        if isActive { cycle(forward ? 1 : -1); return }
        start(shortcutIndex: 0, reverse: !forward, viaGesture: true)
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    func gestureStep(forward: Bool) {
        guard isActive else { return }
        cycle(forward ? 1 : -1)
    }

    func gestureEnded() {
        guard isActive, fromGesture else { return }
        if shortcut.releaseAction == .focusSelected { focusSelected() } else { holdReleased = true }
    }

    /// Opens the switcher from the menu bar ("Show" item): stays open until a choice is made.
    func showFromMenu() {
        start(shortcutIndex: 0, reverse: false)
        holdReleased = true
    }
}
