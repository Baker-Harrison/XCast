import AppKit
import ApplicationServices
import XCastKit

@MainActor
extension WindowManager {
    func refreshFromWindowServer() {
        guard !windows.isEmpty else { return }
        let ids = Array(windows.keys)
        var ptrs: [UnsafeRawPointer?] = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let infos = CGWindowListCreateDescriptionFromArray(CFArrayCreate(nil, &ptrs, ptrs.count, nil)) as? [[CFString: Any]] else { return }
        var changed = false, alive = Set<CGWindowID>(minimumCapacity: infos.count)
        for info in infos {
            guard let wid = (info[kCGWindowNumber] as? NSNumber)?.uint32Value, let w = windows[wid] else { continue }
            alive.insert(wid)
            let layer = (info[kCGWindowLayer] as? NSNumber)?.intValue ?? 0
            let onScreen = (info[kCGWindowIsOnscreen] as? NSNumber)?.boolValue ?? false
            if let b = info[kCGWindowBounds], let bounds = CFCast.dictionary(b as AnyObject),
               let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 0, frame.height > 0, frame != w.frame {
                w.frame = frame; changed = true
            }
            let sp = spaces.spaces(for: wid)
            if sp != w.spaceIds || layer != w.layer { w.spaceIds = sp; w.layer = layer; changed = true }
            let tabbed = !onScreen && !w.isMinimized && !w.app.isHidden && !w.isFullscreen && w.isOnVisibleSpace
            if tabbed != w.isTabbed { w.isTabbed = tabbed; changed = true }
        }
        for wid in ids where !alive.contains(wid) { removeWindow(wid); changed = true }
        if changed { notifyChange() }
    }

    func refreshForShow() {
        reconcileRunningApps()
        spaces.refresh()
        refreshFromWindowServer()
        let now = CFAbsoluteTimeGetCurrent()
        var byApp: [pid_t: [(CGWindowID, AXUIElement)]] = [:]
        for w in windows.values { if let el = w.axElement { byApp[w.app.pid, default: []].append((w.windowId, el)) } }
        for app in apps.values where now - app.lastAXRefresh > 2 {
            app.lastAXRefresh = now
            let known = byApp[app.pid] ?? [], knownIds = Set(known.map(\.0))
            let running = app.runningApp, windowNotifications = Self.windowNotifications
            app.ax.run(optional: true) { [weak self] channel in
                let hidden = running.isHidden, regular = running.activationPolicy == .regular
                let updates = known.map { ($0.0, $0.1.title, $0.1.isMinimized, $0.1.isFullscreen) }
                let fresh: [WindowSnapshot] = channel.element.windows.compactMap { el in
                    guard let wid = el.windowId, !knownIds.contains(wid), el.isActualWindow(app: running) else { return nil }
                    channel.observeWindow(el, wid: wid, notifications: windowNotifications)
                    return WindowSnapshot(el, wid: wid)
                }
                Task { @MainActor in
                    guard let self, self.apps[app.pid] === app else { return }
                    var changed = false
                    if app.isHidden != hidden || app.isRegular != regular { app.isHidden = hidden; app.isRegular = regular; changed = true }
                    for (wid, title, mini, full) in updates {
                        guard let w = self.windows[wid] else { continue }
                        let t = title ?? w.title
                        if w.title != t || w.isMinimized != mini || w.isFullscreen != full {
                            w.title = t; w.isMinimized = mini; w.isFullscreen = full; changed = true
                        }
                    }
                    for s in fresh where self.windows[s.wid] == nil { self.register(s, app: app); changed = true }
                    if changed { self.notifyChange() }
                }
            }
        }
        badges.refresh(apps: Array(apps.values))
    }

    var frontmostWindow: Window? {
        guard let pid = frontPid, let app = apps[pid] else { return nil }
        if app.focusKnown { return app.focusedWindowId.flatMap { windows[$0] } }
        return windows.values.filter { $0.app === app && !$0.isMinimized && $0.isOnVisibleSpace }.max { $0.lastFocusOrder < $1.lastFocusOrder }
    }

    func launcherWindows() -> [Window] {
        var all = ShortcutConfig()
        all.windowlessApps = .hide; all.orderBy = .recentlyFocused
        return list(for: all, screen: nil)
    }

    func list(for shortcut: ShortcutConfig, screen: NSScreen?) -> [Window] {
        let exceptions = prefs.value.exceptions
        func hiddenByException(_ app: Application, title: String?, windowless: Bool) -> Bool {
            exceptions.contains { r in
                r.matches(bundleId: app.bundleId, title: windowless ? nil : title) && (r.hide == .always || (r.hide == .whenNoOpenWindow && windowless))
            }
        }
        func appAllowed(_ app: Application) -> Bool {
            shortcut.appsToShow == .all || (shortcut.appsToShow == .activeApp ? app.pid == frontPid : app.pid != frontPid)
        }
        var primary: [Window] = [], atEnd: [Window] = [], pidsWithWindows = Set<pid_t>()
        func place(_ w: Window, _ policies: [ShowPolicy]) {
            if policies.contains(.hide) { return }
            if policies.contains(.showAtEnd) { atEnd.append(w) } else { primary.append(w) }
        }
        let screenUuid = screen.flatMap(Screens.uuid)
        for w in windows.values where apps[w.app.pid] != nil && w.layer == 0 && (w.isMinimized || (w.frame.width >= 40 && w.frame.height >= 40)) {
            if w.spaceIds.isEmpty && !w.isMinimized && !w.app.isHidden { continue }
            pidsWithWindows.insert(w.app.pid)
            guard appAllowed(w.app), !hiddenByException(w.app, title: w.title, windowless: false) else { continue }
            if shortcut.spacesToShow == .visible && !w.isOnVisibleSpace { continue }
            if shortcut.spacesToShow == .nonVisible && w.isOnVisibleSpace { continue }
            if shortcut.screensToShow == .showingSwitcher, let screen {
                if let s = Screens.screen(forAXRect: w.frame) { if s != screen { continue } }
                else if let uuid = screenUuid, let sp = w.spaceIds.first, let d = spaces.displayForSpace[sp], d != uuid { continue }
            }
            if shortcut.tabs == .singleWindowForAllTabs && w.isTabbed { continue }
            var policies: [ShowPolicy] = []
            if w.isMinimized { policies.append(shortcut.minimizedWindows) }
            if w.app.isHidden { policies.append(shortcut.hiddenWindows) }
            if w.isFullscreen { policies.append(shortcut.fullscreenWindows) }
            place(w, policies)
        }
        for app in apps.values where app.isRegular && !pidsWithWindows.contains(app.pid) && appAllowed(app) && !hiddenByException(app, title: nil, windowless: true) {
            place(Window.windowless(app), app.isHidden ? [shortcut.windowlessApps, shortcut.hiddenWindows] : [shortcut.windowlessApps])
        }
        let sorter = comparator(shortcut.orderBy)
        var result = primary.sorted(by: sorter) + atEnd.sorted(by: sorter)
        if shortcut.grouping == .onePerApp {
            var seen = Set<pid_t>()
            result = result.filter { seen.insert($0.app.pid).inserted }
        }
        return result
    }

    func comparator(_ order: OrderBy) -> (Window, Window) -> Bool {
        func focus(_ w: Window) -> Int { w.isWindowless ? w.app.lastFocusOrder : w.lastFocusOrder }
        switch order {
        case .recentlyFocused: return { focus($0) != focus($1) ? focus($0) > focus($1) : $0.windowId > $1.windowId }
        case .recentlyCreated: return { $0.creationOrder != $1.creationOrder ? $0.creationOrder > $1.creationOrder : $0.windowId > $1.windowId }
        case .alphabeticalApp:
            return {
                let c = $0.app.name.localizedCaseInsensitiveCompare($1.app.name)
                return c != .orderedSame ? c == .orderedAscending : $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .alphabeticalTitle:
            return {
                let c = $0.displayTitle(.windowTitle).localizedCaseInsensitiveCompare($1.displayTitle(.windowTitle))
                return c != .orderedSame ? c == .orderedAscending : focus($0) > focus($1)
            }
        case .spaceOrder:
            return {
                let a = $0.spaceIds.first.flatMap { self.spaces.spaceIndex[$0] } ?? Int.max
                let b = $1.spaceIds.first.flatMap { self.spaces.spaceIndex[$0] } ?? Int.max
                return a != b ? a < b : focus($0) > focus($1)
            }
        }
    }
}
