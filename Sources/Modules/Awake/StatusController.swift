import AppKit
import XCastKit

@MainActor
final class StatusController: NSObject, NSMenuDelegate {
    /// Its own menu bar icon, shown according to `Prefs.menuBarIcon`.
    private var item: NSStatusItem?
    private let menu = NSMenu()
    private var sessions: SessionManager { .shared }
    private var settings: Settings { .shared }

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        refresh()
    }

    /// The "Keep Awake" submenu for XCast's own menu bar menu.
    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: settings.prefs.iconStyle.activeSymbol, accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func teardown() {
        removeItem()
    }

    // MARK: Status item

    private func ensureItem() -> NSStatusItem {
        if let item { return item }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
        self.item = item
        return item
    }

    private func removeItem() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
    }

    func refresh() {
        let style = settings.prefs.iconStyle
        let active = sessions.session
        let visible: Bool
        switch settings.prefs.menuBarIcon {
        case .always: visible = true
        case .whileActive: visible = active != nil
        case .never: visible = false
        }
        guard visible else { removeItem(); return }
        guard let button = ensureItem().button else { return }
        let image = NSImage(systemSymbolName: active != nil ? style.activeSymbol : style.inactiveSymbol,
                            accessibilityDescription: active != nil ? "Keep Awake: session active" : "Keep Awake: inactive")
        image?.isTemplate = true
        button.image = image
        if settings.prefs.showRemainingTime, let remaining = active?.remaining {
            button.title = " " + Fmt.countdown(remaining)
        } else {
            button.title = ""
        }
        button.appearsDisabled = false
        button.toolTip = active.map { "Session active — \($0.kind.title)" } ?? "No active session"
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let secondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if !secondary && settings.prefs.leftClickAction == .toggleSession {
            toggleSession()
        } else if let item {
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        }
    }

    func toggleSession() {
        if let s = sessions.session { endSession(s) } else { sessions.startDefault() }
    }

    private func endSession(_ s: Session) {
        if case .trigger(let id, _) = s.kind { TriggerEngine.shared.userEndedTriggerSession(id) }
        sessions.end(reason: "You ended the session.", notify: false)
    }

    // MARK: Menu construction

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // The same delegate fills both its own icon's menu and the submenu in XCast's menu.
        let embedded = menu !== self.menu

        if let s = sessions.session {
            header(menu, "Session Active", symbol: settings.prefs.iconStyle.activeSymbol)
            info(menu, s.kind.title)
            info(menu, "Started \(Fmt.time(s.started)) · running \(Fmt.duration(Date().timeIntervalSince(s.started)))")
            if let end = s.endDate {
                info(menu, "Ends \(Fmt.dateTime(end)) · \(Fmt.duration(max(0, end.timeIntervalSinceNow))) left")
            }
            add(menu, "End Session", #selector(endCurrent), key: "e", symbol: "stop.circle")
            if s.endDate != nil {
                let ext = NSMenu()
                for m in [5, 15, 30, 60, 120] {
                    add(ext, m < 60 ? "\(m) Minutes" : "\(m / 60) Hour\(m == 60 ? "" : "s")", #selector(extendSession(_:)), obj: m)
                }
                submenu(menu, "Extend Session", ext, symbol: "plus.circle")
            }
        } else {
            header(menu, "No Active Session", symbol: settings.prefs.iconStyle.inactiveSymbol)
            let def = settings.defaultSessionKind
            add(menu, "Start Session (\(def == .indefinite ? "Indefinitely" : def.title.replacingOccurrences(of: "For ", with: "")))",
                #selector(startDefault), symbol: "play.circle")
        }

        submenu(menu, sessions.isActive ? "Start New Session" : "Start Session For…", buildStartMenu(), symbol: "timer")

        menu.addItem(.separator())
        buildOptions(menu)

        menu.addItem(.separator())
        submenu(menu, "Triggers", buildTriggerMenu(), symbol: "bolt.badge.automatic")
        add(menu, "Sleep Display Now", #selector(sleepDisplay), symbol: "display")

        menu.addItem(.separator())
        add(menu, "Keep Awake Settings…", #selector(openSettings), key: embedded ? "" : ",", symbol: "gearshape")
        if !embedded {
            add(menu, "Quit XCast", #selector(quit), key: "q", symbol: "power")
        }
    }

    private func buildStartMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        add(m, "Indefinitely", #selector(startIndefinite), symbol: "infinity")
        m.addItem(.separator())

        let minutes = NSMenu()
        for v in [1, 5, 10, 15, 20, 30, 45] { add(minutes, "\(v) Minute\(v == 1 ? "" : "s")", #selector(startMinutes(_:)), obj: v) }
        submenu(m, "Minutes", minutes, symbol: "clock")

        let hours = NSMenu()
        for v in [1, 2, 3, 4, 5, 6, 8, 10, 12, 24] { add(hours, "\(v) Hour\(v == 1 ? "" : "s")", #selector(startMinutes(_:)), obj: v * 60) }
        submenu(m, "Hours", hours, symbol: "clock.fill")

        add(m, "Custom Duration…", #selector(customDuration), symbol: "slider.horizontal.3")
        add(m, "Until Specific Time…", #selector(untilTime), symbol: "calendar.badge.clock")
        m.addItem(.separator())

        let apps = NSMenu()
        let running = SystemProbe.userApps()
        if running.isEmpty { info(apps, "No apps running") }
        for app in running {
            let i = add(apps, app.localizedName ?? app.bundleIdentifier!, #selector(startWhileApp(_:)),
                        obj: [app.bundleIdentifier!, app.localizedName ?? app.bundleIdentifier!])
            if let icon = app.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); i.image = icon }
        }
        submenu(m, "While App Is Running", apps, symbol: "app.badge.checkmark")
        add(m, "While File Is Downloading…", #selector(whileDownloading), symbol: "arrow.down.circle")
        return m
    }

    private func buildOptions(_ menu: NSMenu) {
        let editingCurrent = sessions.session != nil
        let o = sessions.session?.options ?? settings.prefs.defaultOptions
        info(menu, editingCurrent ? "Current Session Options" : "Default Session Options")
        add(menu, "Allow Display Sleep", #selector(toggleOption(_:)), obj: "display", state: o.allowDisplaySleep)
        add(menu, "Prevent Sleep When Display Is Closed", #selector(toggleOption(_:)), obj: "closed", state: o.preventClosedDisplaySleep)
        add(menu, "Move Cursor Every \(o.moveCursorMinutes) min When Idle", #selector(toggleOption(_:)), obj: "cursor", state: o.moveCursor)
        add(menu, "End Session on Battery Power", #selector(toggleOption(_:)), obj: "battery", state: o.endOnBatteryPower)
        add(menu, "End Session Below \(o.batteryThreshold)% Battery", #selector(toggleOption(_:)), obj: "threshold", state: o.batteryThresholdEnabled)
    }

    private func buildTriggerMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        add(m, "Enable Triggers", #selector(toggleTriggers), state: settings.prefs.triggersEnabled)
        if !settings.prefs.triggers.isEmpty {
            m.addItem(.separator())
            let ctx = ProbeContext()
            for t in settings.prefs.triggers {
                let i = add(m, t.name, #selector(toggleTrigger(_:)), obj: t.id.uuidString, state: t.enabled)
                if t.matches(ctx) { i.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Conditions met")?.tinted(.systemGreen) }
            }
        }
        m.addItem(.separator())
        add(m, "Edit Triggers…", #selector(editTriggers))
        return m
    }

    // MARK: Menu helpers

    private func header(_ m: NSMenu, _ title: String, symbol: String) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        i.isEnabled = false
        m.addItem(i)
    }

    private func info(_ m: NSMenu, _ title: String) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        m.addItem(i)
    }

    @discardableResult
    private func add(_ m: NSMenu, _ title: String, _ action: Selector, key: String = "", obj: Any? = nil,
                     state: Bool = false, symbol: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        i.representedObject = obj
        i.state = state ? .on : .off
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        m.addItem(i)
        return i
    }

    private func submenu(_ m: NSMenu, _ title: String, _ sub: NSMenu, symbol: String? = nil) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = sub
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        m.addItem(i)
    }

    // MARK: Actions

    @objc private func startDefault() { sessions.startDefault() }
    @objc private func startIndefinite() { sessions.start(.indefinite) }
    @objc private func endCurrent() { if let s = sessions.session { endSession(s) } }

    @objc private func startMinutes(_ sender: NSMenuItem) {
        guard let m = sender.representedObject as? Int else { return }
        sessions.start(.duration(Double(m) * 60))
    }

    @objc private func extendSession(_ sender: NSMenuItem) {
        guard let m = sender.representedObject as? Int else { return }
        sessions.extend(by: Double(m) * 60)
    }

    @objc private func startWhileApp(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? [String], v.count == 2 else { return }
        sessions.start(.whileApp(bundleID: v[0], name: v[1]))
    }

    @objc func customDuration() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Start Session for a Custom Duration"
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let h = NSTextField(string: "1"), m = NSTextField(string: "30")
        for f in [h, m] {
            f.alignment = .right
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: 56).isActive = true
        }
        let stack = NSStackView(views: [h, NSTextField(labelWithString: "hours"), m, NSTextField(labelWithString: "minutes")])
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = h
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let total = max(0, Int(h.stringValue) ?? 0) * 60 + max(0, Int(m.stringValue) ?? 0)
        if total > 0 { sessions.start(.duration(Double(total) * 60)) }
    }

    @objc func untilTime() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Keep Awake Until…"
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(3600)
        picker.minDate = Date()
        picker.sizeToFit()
        alert.accessoryView = picker
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if picker.dateValue > Date() { sessions.start(.untilDate(picker.dateValue)) }
    }

    @objc func whileDownloading() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.message = "Choose the file that is downloading. The session ends when the file disappears (renamed on completion) or stops growing for 2 minutes."
        panel.prompt = "Watch"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sessions.start(.whileDownloading(path: url.path))
    }

    @objc private func toggleOption(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        var o = sessions.session?.options ?? settings.prefs.defaultOptions
        switch key {
        case "display": o.allowDisplaySleep.toggle()
        case "closed": o.preventClosedDisplaySleep.toggle()
        case "cursor": o.moveCursor.toggle()
        case "battery": o.endOnBatteryPower.toggle()
        case "threshold": o.batteryThresholdEnabled.toggle()
        default: return
        }
        if sessions.isActive { sessions.updateOptions(o) } else { settings.prefs.defaultOptions = o }
    }

    @objc private func toggleTriggers() {
        settings.prefs.triggersEnabled.toggle()
        TriggerEngine.shared.evaluate()
    }

    @objc private func toggleTrigger(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String, let idx = settings.prefs.triggers.firstIndex(where: { $0.id.uuidString == s }) else { return }
        settings.prefs.triggers[idx].enabled.toggle()
        TriggerEngine.shared.evaluate()
    }

    @objc private func editTriggers() { XCastHost.openSettings("awake") }
    @objc private func openSettings() { XCastHost.openSettings("awake") }
    @objc private func sleepDisplay() { DisplayControl.sleepDisplayNow() }
    @objc private func quit() { NSApp.terminate(nil) }

}

private extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        let config = NSImage.SymbolConfiguration(paletteColors: [color]).applying(.init(scale: .small))
        return withSymbolConfiguration(config) ?? self
    }
}
