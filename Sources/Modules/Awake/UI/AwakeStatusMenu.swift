import AppKit
import XCastKit

@MainActor
final class AwakeStatusMenu: NSObject, NSMenuDelegate {
    private let awake: AwakeModule
    private var sessions: SessionManager { awake.sessions }
    private var settings: SettingsStore<AwakePreferences> { awake.settings }

    init(awake: AwakeModule) {
        self.awake = awake
        super.init()
    }

    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: settings.value.iconStyle.activeSymbol, accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let prefs = settings.value
        if let current = sessions.session {
            header(menu, "Session Active", symbol: prefs.iconStyle.activeSymbol)
            info(menu, current.kind.title)
            info(menu, "Started \(AwakeFormat.time(current.started)) · running \(AwakeFormat.duration(Date().timeIntervalSince(current.started)))")
            if let end = current.endDate {
                info(menu, "Ends \(AwakeFormat.dateTime(end)) · \(AwakeFormat.duration(max(0, end.timeIntervalSinceNow))) left")
            }
            add(menu, "End Session", #selector(endCurrent), key: "e", symbol: "stop.circle")
            if current.endDate != nil {
                let extend = NSMenu()
                for minutes in [5, 15, 30, 60, 120] {
                    add(extend, AwakeFormat.minutesOrHours(minutes), #selector(extendSession(_:)), object: minutes)
                }
                submenu(menu, "Extend Session", extend, symbol: "plus.circle")
            }
        } else {
            header(menu, "No Active Session", symbol: prefs.iconStyle.inactiveSymbol)
            add(menu, "Start Session (\(prefs.defaultSessionKind.shortTitle))", #selector(startDefault), symbol: "play.circle")
        }
        submenu(menu, sessions.isActive ? "Start New Session" : "Start Session For…", startMenu(), symbol: "timer")
        menu.addItem(.separator())
        addOptions(to: menu)
        menu.addItem(.separator())
        submenu(menu, "Triggers", triggerMenu(), symbol: "bolt.badge.automatic")
        add(menu, "Sleep Display Now", #selector(sleepDisplay), symbol: "display")
        menu.addItem(.separator())
        add(menu, "Keep Awake Settings…", #selector(openSettings), symbol: "gearshape")
    }

    private func startMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, "Indefinitely", #selector(startIndefinite), symbol: "infinity")
        menu.addItem(.separator())
        let minutes = NSMenu()
        for value in [1, 5, 10, 15, 20, 30, 45] { add(minutes, AwakeFormat.minutesOrHours(value), #selector(startMinutes(_:)), object: value) }
        submenu(menu, "Minutes", minutes, symbol: "clock")
        let hours = NSMenu()
        for value in [1, 2, 3, 4, 5, 6, 8, 10, 12, 24] {
            add(hours, "\(value) Hour\(value == 1 ? "" : "s")", #selector(startMinutes(_:)), object: value * 60)
        }
        submenu(menu, "Hours", hours, symbol: "clock.fill")
        add(menu, "Custom Duration…", #selector(customDuration), symbol: "slider.horizontal.3")
        add(menu, "Until Specific Time…", #selector(untilTime), symbol: "calendar.badge.clock")
        menu.addItem(.separator())
        let apps = NSMenu()
        let running = SystemProbe.userApps()
        if running.isEmpty { info(apps, "No apps running") }
        for app in running {
            guard let bundleID = app.bundleIdentifier else { continue }
            let name = app.localizedName ?? bundleID
            let item = add(apps, name, #selector(startWhileApp(_:)), object: [bundleID, name])
            if let icon = app.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); item.image = icon }
        }
        submenu(menu, "While App Is Running", apps, symbol: "app.badge.checkmark")
        add(menu, "While File Is Downloading…", #selector(whileDownloading), symbol: "arrow.down.circle")
        return menu
    }

    private func addOptions(to menu: NSMenu) {
        let options = sessions.session?.options ?? settings.value.defaultOptions
        info(menu, sessions.isActive ? "Current Session Options" : "Default Session Options")
        for option in AwakeSessionOption.allCases {
            add(menu, option.menuTitle(options), #selector(toggleOption(_:)), object: option.rawValue, state: option.isOn(options))
        }
    }

    private func triggerMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let prefs = settings.value
        add(menu, "Enable Triggers", #selector(toggleTriggers), state: prefs.triggersEnabled)
        if !prefs.triggers.isEmpty {
            menu.addItem(.separator())
            let readings = awake.system.readings()
            for trigger in prefs.triggers {
                let item = add(menu, trigger.name, #selector(toggleTrigger(_:)), object: trigger.id.uuidString, state: trigger.enabled)
                if trigger.matches(readings) {
                    item.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Conditions met")?.tinted(.systemGreen)
                }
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
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", object: Any? = nil,
                     state: Bool = false, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = object
        item.state = state ? .on : .off
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }

    private func submenu(_ menu: NSMenu, _ title: String, _ sub: NSMenu, symbol: String? = nil) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = sub
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
    }

    @objc private func startDefault() { sessions.startDefault() }
    @objc private func startIndefinite() { sessions.start(.indefinite) }
    @objc private func endCurrent() { awake.endSessionByUser() }
    @objc private func customDuration() { awake.startFromPrompt(AwakeSessionPrompts.customDuration) }
    @objc private func untilTime() { awake.startFromPrompt(AwakeSessionPrompts.untilTime) }
    @objc private func whileDownloading() { awake.startFromPrompt(AwakeSessionPrompts.whileDownloading) }
    @objc private func openSettings() { awake.context.host.openSettings(awake.id) }
    @objc private func sleepDisplay() { DisplayControl.sleepDisplayNow() }

    @objc private func startMinutes(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        sessions.start(.duration(Double(minutes) * 60))
    }

    @objc private func extendSession(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        sessions.extend(by: Double(minutes) * 60)
    }

    @objc private func startWhileApp(_ sender: NSMenuItem) {
        guard let parts = sender.representedObject as? [String], parts.count == 2 else { return }
        sessions.start(.whileApp(bundleID: parts[0], name: parts[1]))
    }

    @objc private func toggleOption(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let option = AwakeSessionOption(rawValue: raw) else { return }
        awake.toggle(option)
    }

    @objc private func toggleTriggers() {
        settings.update { $0.triggersEnabled.toggle() }
    }

    @objc private func toggleTrigger(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.update { prefs in
            guard let index = prefs.triggers.firstIndex(where: { $0.id.uuidString == id }) else { return }
            prefs.triggers[index].enabled.toggle()
        }
    }
}

private extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        let config = NSImage.SymbolConfiguration(paletteColors: [color]).applying(.init(scale: .small))
        return withSymbolConfiguration(config) ?? self
    }
}
