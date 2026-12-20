import AppKit
import XCastKit

@MainActor
enum AwakeSessionPrompts {
    private static func makeAlert(_ title: String, accessory: NSView) -> NSAlert {
        NSApp.activate(); let a = NSAlert(); a.messageText = title; a.addButton(withTitle: "Start"); a.addButton(withTitle: "Cancel"); a.accessoryView = accessory; return a
    }
    static func customDuration() -> SessionKind? {
        let h = NSTextField(string: "1"), m = NSTextField(string: "30")
        [h, m].forEach { $0.alignment = .right; $0.translatesAutoresizingMaskIntoConstraints = false; $0.widthAnchor.constraint(equalToConstant: 56).isActive = true }
        let s = NSStackView(views: [h, NSTextField(labelWithString: "hours"), m, NSTextField(labelWithString: "minutes")]); s.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        let a = makeAlert("Start Session for a Custom Duration", accessory: s); a.window.initialFirstResponder = h
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let total = max(0, Int(h.stringValue) ?? 0) * 60 + max(0, Int(m.stringValue) ?? 0)
        return total > 0 ? .duration(Double(total) * 60) : nil
    }
    static func untilTime() -> SessionKind? {
        let p = NSDatePicker(); p.datePickerStyle = .textFieldAndStepper; p.datePickerElements = [.yearMonthDay, .hourMinute]
        p.dateValue = Date().addingTimeInterval(3600); p.minDate = Date(); p.sizeToFit()
        return makeAlert("Keep Awake Until…", accessory: p).runModal() == .alertFirstButtonReturn && p.dateValue > Date() ? .untilDate(p.dateValue) : nil
    }
    static func whileDownloading() -> SessionKind? {
        NSApp.activate(); let p = NSOpenPanel()
        p.message = "Choose the file that is downloading. The session ends when it disappears or stops growing for 2 minutes."
        p.prompt = "Watch"; p.canChooseFiles = true; p.canChooseDirectories = true; p.treatsFilePackagesAsDirectories = false
        p.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        return p.runModal() == .OK ? p.url.map { .whileDownloading(path: $0.path) } : nil
    }
}

@MainActor
final class AwakeStatusMenu: NSObject, NSMenuDelegate {
    private weak var awake: AwakeModule?
    init(awake: AwakeModule) { self.awake = awake; super.init() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems(); guard let awake else { return }
        let prefs = awake.settings.value, sessions = awake.sessions
        if let c = sessions.session {
            menu.addLabel("Session Active", bold: true, symbol: prefs.iconStyle.activeSymbol); menu.addLabel(c.kind.title)
            menu.addLabel("Started \(AwakeFormat.time(c.started)) · running \(AwakeFormat.duration(Date().timeIntervalSince(c.started)))")
            if let end = c.endDate { menu.addLabel("Ends \(AwakeFormat.dateTime(end)) · \(AwakeFormat.duration(max(0, end.timeIntervalSinceNow))) left") }
            menu.addAction("End Session", symbol: "stop.circle", key: "e") { [weak awake] in awake?.endSessionByUser() }
            if c.endDate != nil {
                menu.addSubmenu("Extend Session", symbol: "plus.circle") { sub in
                    for m in [5] + AwakeFormat.extensionPresets { sub.addAction(AwakeFormat.minutesOrHours(m)) { [weak awake] in awake?.sessions.extend(by: Double(m) * 60) } }
                }
            }
        } else {
            menu.addLabel("No Active Session", bold: true, symbol: prefs.iconStyle.inactiveSymbol)
            menu.addAction("Start Session (\(prefs.defaultSessionKind.shortTitle))", symbol: "play.circle") { [weak awake] in awake?.sessions.startDefault() }
        }
        menu.addSubmenu(sessions.isActive ? "Start New Session" : "Start Session For…", symbol: "timer") { sub in
            sub.addAction("Indefinitely", symbol: "infinity") { [weak awake] in awake?.sessions.start(.indefinite) }
            sub.addItem(.separator())
            sub.addSubmenu("Minutes", symbol: "clock") { m in for v in [1, 5, 10, 15, 20, 30, 45] { m.addAction(AwakeFormat.minutesOrHours(v)) { [weak awake] in awake?.sessions.start(.duration(Double(v) * 60)) } } }
            sub.addSubmenu("Hours", symbol: "clock.fill") { h in for v in [1, 2, 3, 4, 5, 6, 8, 10, 12, 24] { h.addAction(AwakeFormat.minutesOrHours(v * 60)) { [weak awake] in awake?.sessions.start(.duration(Double(v) * 3600)) } } }
            sub.addAction("Custom Duration…", symbol: "slider.horizontal.3") { [weak awake] in awake?.startFromPrompt(AwakeSessionPrompts.customDuration) }
            sub.addAction("Until Specific Time…", symbol: "calendar.badge.clock") { [weak awake] in awake?.startFromPrompt(AwakeSessionPrompts.untilTime) }
            sub.addItem(.separator())
            sub.addSubmenu("While App Is Running", symbol: "app.badge.checkmark") { apps in
                let running = SystemProbe.userApps()
                if running.isEmpty { apps.addLabel("No apps running") }
                for app in running {
                    guard let id = app.bundleIdentifier else { continue }
                    let name = app.localizedName ?? id
                    let item = apps.addAction(name) { [weak awake] in awake?.sessions.start(.whileApp(bundleID: id, name: name)) }
                    if let icon = app.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); item.image = icon }
                }
            }
            sub.addAction("While File Is Downloading…", symbol: "arrow.down.circle") { [weak awake] in awake?.startFromPrompt(AwakeSessionPrompts.whileDownloading) }
        }
        menu.addItem(.separator())
        let opts = sessions.session?.options ?? prefs.defaultOptions
        menu.addLabel(sessions.isActive ? "Current Session Options" : "Default Session Options")
        for opt in AwakeSessionOption.allCases { menu.addAction(opt.menuTitle(opts), state: opt.isOn(opts)) { [weak awake] in awake?.toggle(opt) } }
        menu.addItem(.separator())
        menu.addSubmenu("Triggers", symbol: "bolt.badge.automatic") { sub in
            sub.addAction("Enable Triggers", state: prefs.triggersEnabled) { [weak awake] in awake?.settings.update { $0.triggersEnabled.toggle() } }
            if !prefs.triggers.isEmpty {
                sub.addItem(.separator())
                let readings = awake.system.readings()
                let dot = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Conditions met")?.withSymbolConfiguration(.init(paletteColors: [.systemGreen]).applying(.init(scale: .small)))
                for t in prefs.triggers {
                    let item = sub.addAction(t.name, state: t.enabled) { [weak awake] in awake?.settings.update { if let i = $0.triggers.firstIndex(where: { $0.id == t.id }) { $0.triggers[i].enabled.toggle() } } }
                    if t.matches(readings) { item.image = dot }
                }
            }
            sub.addItem(.separator())
            sub.addAction("Edit Triggers…") { [weak awake] in if let awake { awake.context.host.openSettings(awake.id) } }
        }
        menu.addAction("Sleep Display Now", symbol: "display") { SystemProbe.sleepDisplayNow() }
        menu.addItem(.separator())
        menu.addAction("Keep Awake Settings…", symbol: "gearshape") { [weak awake] in if let awake { awake.context.host.openSettings(awake.id) } }
    }
}
