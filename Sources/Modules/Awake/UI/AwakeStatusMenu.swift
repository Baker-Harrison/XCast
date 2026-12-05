import AppKit
import XCastKit

@MainActor
final class AwakeStatusMenu: NSObject, NSMenuDelegate {
    private weak var awake: AwakeModule?
    init(awake: AwakeModule) { self.awake = awake; super.init() }

    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu(); sub.delegate = self; sub.autoenablesItems = false
        let item = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: awake?.settings.value.iconStyle.activeSymbol ?? "bolt.fill", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let awake else { return }
        let prefs = awake.settings.value, sessions = awake.sessions
        if let current = sessions.session {
            header(menu, "Session Active", symbol: prefs.iconStyle.activeSymbol)
            info(menu, current.kind.title)
            info(menu, "Started \(AwakeFormat.time(current.started)) · running \(AwakeFormat.duration(Date().timeIntervalSince(current.started)))")
            if let end = current.endDate { info(menu, "Ends \(AwakeFormat.dateTime(end)) · \(AwakeFormat.duration(max(0, end.timeIntervalSinceNow))) left") }
            add(menu, "End Session", #selector(endCurrent), key: "e", symbol: "stop.circle")
            if current.endDate != nil {
                let extend = NSMenu()
                for m in [5] + AwakeFormat.extensionPresets { add(extend, AwakeFormat.minutesOrHours(m), #selector(extendSession(_:)), object: m) }
                submenu(menu, "Extend Session", extend, symbol: "plus.circle")
            }
        } else {
            header(menu, "No Active Session", symbol: prefs.iconStyle.inactiveSymbol)
            add(menu, "Start Session (\(prefs.defaultSessionKind.shortTitle))", #selector(startDefault), symbol: "play.circle")
        }
        submenu(menu, sessions.isActive ? "Start New Session" : "Start Session For…", startMenu(), symbol: "timer")
        menu.addItem(.separator())
        let options = sessions.session?.options ?? prefs.defaultOptions
        info(menu, sessions.isActive ? "Current Session Options" : "Default Session Options")
        for opt in AwakeSessionOption.allCases { add(menu, opt.menuTitle(options), #selector(toggleOption(_:)), object: opt.rawValue, state: opt.isOn(options)) }
        menu.addItem(.separator())
        submenu(menu, "Triggers", triggerMenu(awake: awake), symbol: "bolt.badge.automatic")
        add(menu, "Sleep Display Now", #selector(sleepDisplay), symbol: "display")
        menu.addItem(.separator())
        add(menu, "Keep Awake Settings…", #selector(openSettings), symbol: "gearshape")
    }

    private func startMenu() -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        add(menu, "Indefinitely", #selector(startIndefinite), symbol: "infinity")
        menu.addItem(.separator())
        let minutes = NSMenu()
        for v in [1, 5, 10, 15, 20, 30, 45] { add(minutes, AwakeFormat.minutesOrHours(v), #selector(startMinutes(_:)), object: v) }
        submenu(menu, "Minutes", minutes, symbol: "clock")
        let hours = NSMenu()
        for v in [1, 2, 3, 4, 5, 6, 8, 10, 12, 24] { add(hours, AwakeFormat.minutesOrHours(v * 60), #selector(startMinutes(_:)), object: v * 60) }
        submenu(menu, "Hours", hours, symbol: "clock.fill")
        add(menu, "Custom Duration…", #selector(customDuration), symbol: "slider.horizontal.3")
        add(menu, "Until Specific Time…", #selector(untilTime), symbol: "calendar.badge.clock")
        menu.addItem(.separator())
        let apps = NSMenu(), running = SystemProbe.userApps()
        if running.isEmpty { info(apps, "No apps running") }
        for app in running {
            guard let bundleID = app.bundleIdentifier else { continue }
            let item = add(apps, app.localizedName ?? bundleID, #selector(startWhileApp(_:)), object: [bundleID, app.localizedName ?? bundleID])
            if let icon = app.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); item.image = icon }
        }
        submenu(menu, "While App Is Running", apps, symbol: "app.badge.checkmark")
        add(menu, "While File Is Downloading…", #selector(whileDownloading), symbol: "arrow.down.circle")
        return menu
    }

    private func triggerMenu(awake: AwakeModule) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        let prefs = awake.settings.value
        add(menu, "Enable Triggers", #selector(toggleTriggers), state: prefs.triggersEnabled)
        if !prefs.triggers.isEmpty {
            menu.addItem(.separator())
            let readings = awake.system.readings()
            let dotConfig = NSImage.SymbolConfiguration(paletteColors: [.systemGreen]).applying(.init(scale: .small))
            let greenDot = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Conditions met")?.withSymbolConfiguration(dotConfig)
            for trigger in prefs.triggers {
                let item = add(menu, trigger.name, #selector(toggleTrigger(_:)), object: trigger.id.uuidString, state: trigger.enabled)
                if trigger.matches(readings) { item.image = greenDot }
            }
        }
        menu.addItem(.separator())
        add(menu, "Edit Triggers…", #selector(openSettings))
        return menu
    }

    private func header(_ menu: NSMenu, _ title: String, symbol: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.isEnabled = false
        menu.addItem(item)
    }

    private func info(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""); item.isEnabled = false; menu.addItem(item)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", object: Any? = nil, state: Bool = false, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self; item.representedObject = object; item.state = state ? .on : .off
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }

    private func submenu(_ menu: NSMenu, _ title: String, _ sub: NSMenu, symbol: String? = nil) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""); item.submenu = sub
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
    }

    @objc private func startDefault() { awake?.sessions.startDefault() }
    @objc private func startIndefinite() { awake?.sessions.start(.indefinite) }
    @objc private func endCurrent() { awake?.endSessionByUser() }
    @objc private func customDuration() { awake?.startFromPrompt(AwakeSessionPrompts.customDuration) }
    @objc private func untilTime() { awake?.startFromPrompt(AwakeSessionPrompts.untilTime) }
    @objc private func whileDownloading() { awake?.startFromPrompt(AwakeSessionPrompts.whileDownloading) }
    @objc private func openSettings() { if let awake { awake.context.host.openSettings(awake.id) } }
    @objc private func sleepDisplay() { DisplayControl.sleepDisplayNow() }
    @objc private func toggleTriggers() { awake?.settings.update { $0.triggersEnabled.toggle() } }
    @objc private func startMinutes(_ s: NSMenuItem) { if let m = s.representedObject as? Int { awake?.sessions.start(.duration(Double(m) * 60)) } }
    @objc private func extendSession(_ s: NSMenuItem) { if let m = s.representedObject as? Int { awake?.sessions.extend(by: Double(m) * 60) } }
    @objc private func startWhileApp(_ s: NSMenuItem) { if let p = s.representedObject as? [String], p.count == 2 { awake?.sessions.start(.whileApp(bundleID: p[0], name: p[1])) } }
    @objc private func toggleOption(_ s: NSMenuItem) { if let r = s.representedObject as? String, let o = AwakeSessionOption(rawValue: r) { awake?.toggle(o) } }
    @objc private func toggleTrigger(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        awake?.settings.update { if let i = $0.triggers.firstIndex(where: { $0.id.uuidString == id }) { $0.triggers[i].enabled.toggle() } }
    }
}
