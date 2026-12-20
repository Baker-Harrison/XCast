import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class CaptureModule: XCastModule {
    public let id = "capture", name = "Capture", symbol = "camera.viewfinder", color = Color.pink
    public let summary = "Screenshots, screen and GIF recordings, annotation, pins, scrolling capture and text recognition."
    let services: CaptureServices
    private var started = false, menuDelegate: CaptureMenuDelegate?

    public init(context: ModuleContext) { self.services = CaptureServices(context: context) }
    init(services: CaptureServices) { self.services = services }

    public func start() {
        guard !started else { return }; started = true
        if !services.config.keepHistory { services.history.clear() }
        menuDelegate = CaptureMenuDelegate(services: services)
        services.recordingFlow.onStateChange = { [weak self] _ in self?.updateRecordingStatus() }
        if services.config.useSystemShortcuts { SystemShortcuts.apply(takeOver: true) }
        services.hotkeys.handler = { [weak self] in self?.services.perform($0) }
        services.hotkeys.isActive = true; services.hotkeys.reload()
    }

    public func stop() {
        guard started else { return }; started = false
        services.hotkeys.isActive = false; services.hotkeys.unregisterAll(); services.hotkeys.handler = nil
        if services.config.useSystemShortcuts { SystemShortcuts.apply(takeOver: false) }
        services.stopAll(); services.context.host.setMenuBarStatus(nil, for: id); menuDelegate = nil
    }

    private func updateRecordingStatus() {
        let flow = services.recordingFlow
        guard flow.isRecording else { services.context.host.setMenuBarStatus(nil, for: id); return }
        services.context.host.setMenuBarStatus(MenuBarStatus(symbol: flow.phase == .paused ? "pause.circle.fill" : "record.circle.fill", text: services.config.recStatusItem ? flow.elapsedString : nil, importance: .recording), for: id)
    }

    public func commands() -> [ModuleCommand] {
        let base = ["screenshot", "capture", "xshot", "cleanshot", "screen shot", "snap", "grab"], services = self.services, flow = services.recordingFlow
        var list: [ModuleCommand] = []
        func action(_ a: HotkeyAction, symbol: String? = nil, subtitle: String? = nil, keywords: [String], extras: [ModuleAction] = []) {
            list.append(ModuleCommand(id: a.rawValue, title: a.title, subtitle: subtitle, icon: .symbol(symbol ?? a.symbol, color), keywords: base + keywords, action: .run { services.performFromLauncher(a); return nil })
                .accessory(services.hotkeys.hotkey(for: a)?.displayString).extraActions(extras))
        }
        if flow.isRecording {
            let paused = flow.phase == .paused
            list.append(ModuleCommand(id: "stop-recording", title: "Stop Recording", subtitle: paused ? "Paused" : "Recording", icon: .symbol("stop.circle.fill", .red), keywords: base + ["record", "recording", "stop", "finish", "video", "gif"], action: .run { Task { await flow.stop() }; return nil })
                .accessory(services.hotkeys.hotkey(for: .recordVideo)?.displayString)
                .extraActions([
                    ModuleAction(paused ? "Resume Recording" : "Pause Recording", symbol: paused ? "play.fill" : "pause.fill") { flow.togglePause(); return nil },
                    ModuleAction("Restart Recording", symbol: "arrow.counterclockwise") { flow.restart(); return nil },
                    ModuleAction("Discard Recording", symbol: "trash") { flow.cancel(); return "Recording discarded" },
                ]).metric(value: flow.elapsedString, caption: paused ? "Recording paused" : "Recording"))
        }
        let entries: [(HotkeyAction, [String])] = [
            (.captureArea, ["area", "region", "selection", "crop"]), (.captureWindow, ["window", "app"]), (.captureFullscreen, ["fullscreen", "full screen", "whole screen", "display"]),
            (.capturePrevious, ["previous", "last", "again", "repeat"]), (.scrolling, ["scrolling", "scroll", "long", "full page", "webpage"]),
            (.ocr, ["ocr", "text", "recognize", "copy text", "qr", "barcode"]), (.allInOne, ["all in one", "allinone", "toolbar", "modes"]),
        ]
        entries.forEach { action($0.0, keywords: $0.1) }
        action(.selfTimer, subtitle: "\(services.config.clampedTimerSeconds) seconds", keywords: ["timer", "delay", "countdown", "self timer"],
               extras: [3, 5, 10].map { s in ModuleAction("Self-Timer: \(s) Seconds", symbol: "timer") { services.afterLauncher { services.coordinator.selfTimer(seconds: s) }; return nil } })
        if !flow.isRecording {
            action(.recordVideo, keywords: ["record", "recording", "video", "screencast", "movie", "mp4"])
            action(.recordGIF, keywords: ["record", "recording", "gif", "animation"])
        }
        let lastImg = services.history.items.first { $0.kind == .image }, count = services.history.items.count
        list.append(ModuleCommand(id: "pin-last", title: "Pin Last Capture", subtitle: lastImg.map { Self.dateText($0.date) } ?? "No screenshots yet", icon: .symbol("pin.fill", color), keywords: base + ["pin", "float", "on top", "last", "recent"], action: .run { [weak self] in guard let it = self?.services.history.items.first(where: { $0.kind == .image }) else { return "No screenshot to pin" }; self?.services.pin(it); return nil }))
        action(.history, keywords: ["history", "recent", "captures", "library", "screenshots"])
        list.append(ModuleCommand(id: "search", title: "Search Captures", subtitle: count == 1 ? "1 capture" : "\(count) captures", icon: .symbol("photo.on.rectangle.angled", color), keywords: base + ["history", "recent", "find", "recordings"], action: .grid(title: "Captures", placeholder: "Search captures: try “gif”, “today” or a size…", columns: 3) { [weak self] in self?.historyCommands() ?? [] }))
        action(.toggleDesktopIcons, symbol: services.desktopIcons.hidden ? "eye" : "eye.slash", subtitle: services.desktopIcons.hidden ? "Desktop icons are hidden" : "Desktop icons are showing", keywords: ["desktop", "icons", "hide", "show", "clean", "presentation"])
        action(.annotateClipboard, keywords: ["annotate", "markup", "edit", "clipboard", "paste"])
        action(.pinClipboard, keywords: ["pin", "clipboard", "float"])
        list.append(ModuleCommand(id: "open-image", title: "Annotate Image File…", subtitle: "Open an image in the annotation editor", icon: .symbol("pencil.and.outline", color), keywords: base + ["annotate", "markup", "edit", "open", "file", "image"], action: .run { services.coordinator.openImageFile(); return nil }))
        if !services.pins.all.isEmpty {
            list.append(ModuleCommand(id: "unlock-pins", title: "Unlock Pinned Images", icon: .symbol("lock.open", color), keywords: base + ["pin", "unlock", "click through"], action: .run { services.pins.unlockAll(); return "Pinned images unlocked" }))
            list.append(ModuleCommand(id: "close-pins", title: "Close All Pinned Images", subtitle: "\(services.pins.all.count) pinned", icon: .symbol("pin.slash", color), keywords: base + ["pin", "close", "unpin", "remove"], action: .run { services.pins.closeAll(); return "Closed pinned images" }))
        }
        list.append(ModuleCommand(id: "settings", title: "Capture Settings", icon: .symbol("gearshape.fill", color), keywords: base + ["preferences", "options", "shortcuts"], action: .run { services.openSettings(); return nil }))
        return list
    }

    public func releaseMemory() { guard started else { return }; services.history.purgeCaches(); services.clipboard.releaseMemory(); services.screenCapture.clearPrefetch() }

    public func results(for query: String) -> [ModuleCommand] {
        guard let s = Self.parseTimer(query) else { return [] }; let services = self.services
        return [ModuleCommand(id: "timer-\(s)", title: "Capture Area in \(s) Seconds", subtitle: "Self-Timer", icon: .symbol("timer", color), action: .run { services.afterLauncher { services.coordinator.selfTimer(seconds: s) }; return nil })]
    }

    private nonisolated static let timerRegex = try? NSRegularExpression(pattern: #"^(?:self[- ]?timer|timer|(?:screenshot|capture|screen ?shot)\s+in)\s+(\d{1,2})\s*(?:s|secs?|seconds?)?$"#)
    nonisolated static func parseTimer(_ query: String) -> Int? {
        let t = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let m = timerRegex?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t), let n = Int(t[r]), (1...60).contains(n) else { return nil }
        return n
    }

    private func historyCommands() -> [ModuleCommand] {
        let services = self.services, history = services.history, now = Date(), cal = Calendar.current
        return history.items.map { item in
            let file = history.shareURL(item), sizeStr = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
            let kind = Self.kindName(item.kind), dims = "\(item.width) × \(item.height)", id = item.id
            var kw = [kind, item.kind.rawValue, Self.dateText(item.date), dims, "\(item.width)", "\(item.height)"] + (item.kind == .image ? ["screenshot", "image"] : ["recording", "movie"])
            if let saved = item.savedURL { kw.append(saved.deletingPathExtension().lastPathComponent) }
            var extras: [ModuleAction] = [
                ModuleAction("Copy", symbol: "doc.on.doc", shortcut: .command("c"), showsOnHover: true) { history.item(id: id).map { services.copy($0) } },
                ModuleAction("Copy File", symbol: "doc.badge.arrow.up", shortcut: ModuleShortcut("c", [.command, .shift])) { guard let it = history.item(id: id) else { return nil }; services.clipboard.copyFile(history.shareURL(it)); return "Copied file" },
            ]
            if item.kind == .image {
                extras += [ModuleAction("Copy Text", symbol: "text.viewfinder") { if let it = history.item(id: id) { services.ocr(it) }; return nil },
                           ModuleAction("Pin to Screen", symbol: "pin") { if let it = history.item(id: id) { services.pin(it) }; return nil }]
            } else if item.kind == .video { extras.append(ModuleAction("Edit Video", symbol: "film") { if let it = history.item(id: id) { services.videoEditor.open(it) }; return nil }) }
            extras += [
                ModuleAction("Open in Default App", symbol: "arrow.up.forward.app") { if let it = history.item(id: id) { NSWorkspace.shared.open(history.shareURL(it)) }; return nil },
                ModuleAction("Show in Finder", symbol: "folder") { if let it = history.item(id: id) { services.reveal(it) }; return nil },
                ModuleAction("Move to Trash", symbol: "trash", isDestructive: true, keepsLauncherOpen: true, shortcut: .commandDelete, showsOnHover: true) { guard let it = history.item(id: id) else { return nil }; services.trash(it); return "Moved to Trash" },
            ]
            let openItem: @MainActor () -> String? = { if let it = history.item(id: id) { services.open(it) }; return nil }
            return ModuleCommand(id: "item-\(id.uuidString)", title: Self.tileTime(item.date, now: now, cal: cal), subtitle: [dims, sizeStr, kind].compactMap { $0 }.joined(separator: " · "), icon: .preview(file.path, fallback: Self.kindSymbol(item.kind), color), keywords: kw, action: item.kind == .image ? .runInLauncher(openItem) : .run(openItem))
                .extraActions(extras).section(Self.sectionTitle(item.date, now: now, cal: cal)).badge(item.kind == .image ? nil : kind.uppercased()).actionTitle(item.kind == .image ? "Annotate" : item.kind == .video ? "Edit Video" : "Open")
        }
    }

    nonisolated static func sectionTitle(_ date: Date, now: Date, cal: Calendar) -> String {
        if cal.isDate(date, inSameDayAs: now) { return "Today" }
        let start = cal.startOfDay(for: now)
        if let y = cal.date(byAdding: .day, value: -1, to: start), date >= y { return "Yesterday" }
        if let w = cal.date(byAdding: .day, value: -7, to: start), date >= w { return "Previous 7 Days" }
        return date.formatted(.dateTime.month(.wide).year())
    }
    nonisolated static func tileTime(_ date: Date, now: Date, cal: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened), start = cal.startOfDay(for: now)
        if let y = cal.date(byAdding: .day, value: -1, to: start), date >= y { return time }
        if let w = cal.date(byAdding: .day, value: -7, to: start), date >= w { return date.formatted(.dateTime.weekday(.wide)) + ", " + time }
        return date.formatted(.dateTime.month(.abbreviated).day()) + ", " + time
    }
    static func kindName(_ k: CaptureItem.Kind) -> String { switch k { case .image: "Screenshot"; case .video: "Recording"; case .gif: "GIF" } }
    static func kindSymbol(_ k: CaptureItem.Kind) -> String { switch k { case .image: "photo"; case .video: "film"; case .gif: "photo.stack" } }
    static func dateText(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .shortened) }

    public func livePills() -> [ModuleLivePill] {
        let flow = services.recordingFlow; guard flow.isRecording else { return [] }
        return [ModuleLivePill(id: "capture-recording", moduleID: id, title: flow.elapsedString, subtitle: flow.phase == .paused ? "Recording · Paused" : "Recording", symbol: "record.circle.fill", tint: XCastAccent.recording, priority: 100, openAction: { [weak self] in if let self { self.services.context.host.openWorkspace(self.id) } }, quickAction: { Task { await flow.stop() }; return "Stopping recording" }, quickActionSymbol: "stop.fill", quickActionHelp: "Stop Recording")]
    }
    public func workspace() -> ModuleWorkspace? { let s = services; return ModuleWorkspace(id: id, title: "Captures", symbol: symbol, tint: color, subtitle: "Screenshots, recordings, OCR and quick capture tools", makeView: { AnyView(CaptureWorkspaceView(services: s)) }) }
    public func settingsView() -> AnyView? { AnyView(CaptureSettingsView(settings: services.settings, hotkeys: services.hotkeys, history: services.history)) }

    public func menuItems() -> [NSMenuItem] {
        guard let menuDelegate else { return [] }; var items: [NSMenuItem] = []; let flow = services.recordingFlow
        if flow.isRecording { let tmp = NSMenu(); items.append(tmp.addAction("Stop Recording (\(flow.elapsedString))", symbol: "stop.circle.fill") { Task { await flow.stop() } }); tmp.removeAllItems() }
        items.append(submenu(delegate: menuDelegate, autoenablesItems: true) { $0.addItem(NSMenuItem(title: name, action: nil, keyEquivalent: "")) })
        return items
    }

    public var permissions: [ModulePermission] { [
        ModulePermission(.screenRecording, reason: "Take screenshots and record your screen."),
        ModulePermission(.microphone, reason: "Record your voice with screen recordings, when you turn the microphone on.", required: false),
        ModulePermission(.camera, reason: "Show a webcam overlay while recording, when you turn it on.", required: false),
        ModulePermission(.accessibility, reason: "Show keystrokes in recordings and auto-scroll during scrolling capture.", required: false),
    ] }
}

@MainActor
private final class CaptureMenuDelegate: NSObject, NSMenuDelegate {
    unowned let services: CaptureServices
    init(services: CaptureServices) { self.services = services }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems(); let flow = services.recordingFlow, services = self.services
        func add(_ a: HotkeyAction, title: String? = nil) {
            let item = menu.addAction(title ?? a.title, symbol: a.symbol) { services.perform(a) }
            if let hk = services.hotkeys.hotkey(for: a), let ch = KeyNames.character(for: Int(hk.keyCode), asciiLayout: true), ch.count == 1 { item.keyEquivalent = ch.lowercased(); item.keyEquivalentModifierMask = hk.modifierFlags }
        }
        if flow.isRecording {
            let paused = flow.phase == .paused
            menu.addAction("Stop Recording (\(flow.elapsedString))", symbol: "stop.circle.fill") { Task { await flow.stop() } }
            menu.addAction(paused ? "Resume Recording" : "Pause Recording", symbol: paused ? "play.circle" : "pause.circle") { flow.togglePause() }
            menu.addItem(.separator())
        }
        add(.allInOne); menu.addItem(.separator())
        for a: HotkeyAction in [.captureArea, .capturePrevious, .captureFullscreen, .captureWindow, .selfTimer] { add(a) }
        menu.addSubmenu("Self-Timer Delay", symbol: "timer.circle") { sub in [3, 5, 10].forEach { (s: Int) in sub.addAction("\(s) seconds") { services.coordinator.selfTimer(seconds: s) } } }
        add(.scrolling); add(.ocr); menu.addItem(.separator())
        add(.recordVideo, title: flow.isActive ? "Stop Recording" : nil); add(.recordGIF); menu.addItem(.separator())
        menu.addAction("Open Image in Annotator…", symbol: "pencil.and.outline") { services.coordinator.openImageFile() }
        add(.annotateClipboard); add(.pinClipboard)
        if !services.pins.all.isEmpty {
            menu.addAction("Unlock Pinned Images", symbol: "lock.open") { services.pins.unlockAll() }
            menu.addAction("Close All Pinned Images", symbol: "pin.slash") { services.pins.closeAll() }
        }
        add(.toggleDesktopIcons, title: services.desktopIcons.hidden ? "Show Desktop Icons" : "Hide Desktop Icons")
        add(.history, title: "Capture History"); menu.addItem(.separator())
        menu.addAction("Capture Settings…", symbol: "gearshape") { services.openSettings() }
    }
}
