import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class CaptureModule: XCastModule {
    public let id = "capture"
    public let name = "Capture"
    public let summary = "Screenshots, screen and GIF recordings, annotation, pins, scrolling capture and text recognition."
    public let symbol = "camera.viewfinder"
    public let color = Color.pink

    let services: CaptureServices
    private var started = false
    private let fileInfoCache = CaptureFileInfoCache()
    private var menu: CaptureMenu?
    private var recordingStatus: RecordingStatus?

    public init(context: ModuleContext) {
        self.services = CaptureServices(context: context)
    }

    init(services: CaptureServices) {
        self.services = services
    }

    public func start() {
        guard !started else { return }
        started = true
        if !services.config.keepHistory { services.history.clear() }

        menu = CaptureMenu(services: services)
        recordingStatus = RecordingStatus(services: services)
        services.recordingFlow.onStateChange = { [weak self] _ in self?.recordingStatus?.refresh() }

        if services.config.useSystemShortcuts { SystemShortcuts.apply(takeOver: true) }
        services.hotkeys.handler = { [weak self] in self?.services.perform($0) }
        services.hotkeys.isActive = true
        services.hotkeys.reload()
    }

    public func stop() {
        guard started else { return }
        started = false

        services.hotkeys.isActive = false
        services.hotkeys.unregisterAll()
        services.hotkeys.handler = nil
        if services.config.useSystemShortcuts { SystemShortcuts.apply(takeOver: false) }

        services.stopAll()
        recordingStatus?.teardown()
        recordingStatus = nil
        menu = nil
    }

    public func commands() -> [ModuleCommand] {
        let base = ["screenshot", "capture", "xshot", "cleanshot", "screen shot", "snap", "grab"]
        var list: [ModuleCommand] = []
        let services = self.services

        func action(_ a: HotkeyAction, _ title: String? = nil, symbol: String, subtitle: String? = nil, keywords: [String] = [],
                    extras: [ModuleAction] = []) {
            list.append(ModuleCommand(id: a.rawValue, title: title ?? a.title, subtitle: subtitle, icon: .symbol(symbol, color),
                                      keywords: base + keywords, action: .run {
                services.performFromLauncher(a)
                return nil
            })
            .accessory(shortcut(a))
            .extraActions(extras))
        }

        let flow = services.recordingFlow
        if flow.isRecording {
            let paused = flow.ui.phase == .paused
            list.append(ModuleCommand(
                id: "stop-recording", title: "Stop Recording", subtitle: paused ? "Paused" : "Recording",
                icon: .symbol("stop.circle.fill", .red), keywords: base + ["record", "recording", "stop", "finish", "video", "gif"],
                action: .run { Task { await flow.stop() }; return nil })
                .accessory(shortcut(.recordVideo))
                .extraActions([
                    ModuleAction(paused ? "Resume Recording" : "Pause Recording", symbol: paused ? "play.fill" : "pause.fill") {
                        flow.togglePause(); return nil
                    },
                    ModuleAction("Restart Recording", symbol: "arrow.counterclockwise") { flow.restart(); return nil },
                    ModuleAction("Discard Recording", symbol: "trash") { flow.cancel(); return "Recording discarded" },
                ])
                .metric(value: flow.elapsedString, caption: paused ? "Recording paused" : "Recording"))
        }

        action(.captureArea, symbol: "rectangle.dashed", keywords: ["area", "region", "selection", "crop"])
        action(.captureWindow, symbol: "macwindow", keywords: ["window", "app"])
        action(.captureFullscreen, symbol: "display", keywords: ["fullscreen", "full screen", "whole screen", "display"])
        action(.capturePrevious, symbol: "arrow.clockwise.square", keywords: ["previous", "last", "again", "repeat"])
        action(.selfTimer, symbol: "timer", subtitle: "\(services.config.clampedTimerSeconds) seconds",
               keywords: ["timer", "delay", "countdown", "self timer"],
               extras: [3, 5, 10].map { s in
                   ModuleAction("Self-Timer: \(s) Seconds", symbol: "timer") {
                       services.afterLauncher { services.coordinator.selfTimer(seconds: s) }
                       return nil
                   }
               })
        action(.scrolling, symbol: "arrow.up.and.down.text.horizontal", keywords: ["scrolling", "scroll", "long", "full page", "webpage"])
        action(.ocr, symbol: "text.viewfinder", keywords: ["ocr", "text", "recognize", "copy text", "qr", "barcode"])
        action(.allInOne, symbol: "square.grid.2x2", keywords: ["all in one", "allinone", "toolbar", "modes"])
        if !flow.isRecording {
            action(.recordVideo, symbol: "record.circle", keywords: ["record", "recording", "video", "screencast", "movie", "mp4"])
            action(.recordGIF, symbol: "photo.stack", keywords: ["record", "recording", "gif", "animation"])
        }
        list.append(ModuleCommand(id: "pin-last", title: "Pin Last Capture", subtitle: lastImage.map { Self.dateText($0.date) } ?? "No screenshots yet",
                                  icon: .symbol("pin.fill", color), keywords: base + ["pin", "float", "on top", "last", "recent"],
                                  action: .run { [weak self] in self?.pinLast() }))
        action(.history, symbol: "clock.arrow.circlepath", keywords: ["history", "recent", "captures", "library", "screenshots"])
        list.append(searchCommand())
        action(.toggleDesktopIcons, symbol: services.desktopIcons.hidden ? "eye" : "eye.slash",
               subtitle: services.desktopIcons.hidden ? "Desktop icons are hidden" : "Desktop icons are showing",
               keywords: ["desktop", "icons", "hide", "show", "clean", "presentation"])
        action(.annotateClipboard, symbol: "doc.on.clipboard", keywords: ["annotate", "markup", "edit", "clipboard", "paste"])
        action(.pinClipboard, symbol: "pin", keywords: ["pin", "clipboard", "float"])
        list.append(ModuleCommand(id: "open-image", title: "Annotate Image File…", subtitle: "Open an image in the annotation editor",
                                  icon: .symbol("pencil.and.outline", color), keywords: base + ["annotate", "markup", "edit", "open", "file", "image"],
                                  action: .run { services.coordinator.openImageFile(); return nil }))
        if !services.pins.all.isEmpty {
            list.append(ModuleCommand(id: "unlock-pins", title: "Unlock Pinned Images", icon: .symbol("lock.open", color),
                                      keywords: base + ["pin", "unlock", "click through"],
                                      action: .run { services.pins.unlockAll(); return "Pinned images unlocked" }))
            list.append(ModuleCommand(id: "close-pins", title: "Close All Pinned Images", subtitle: "\(services.pins.all.count) pinned",
                                      icon: .symbol("pin.slash", color), keywords: base + ["pin", "close", "unpin", "remove"],
                                      action: .run { services.pins.closeAll(); return "Closed pinned images" }))
        }
        list.append(ModuleCommand(id: "settings", title: "Capture Settings", icon: .symbol("gearshape.fill", color),
                                  keywords: base + ["preferences", "options", "shortcuts"],
                                  action: .run { services.openSettings(); return nil }))
        return list
    }

    public func releaseMemory() {
        guard started else { return }
        services.history.purgeCaches()
        fileInfoCache.removeAll()
        DigitLabel.purgeCache()
    }

    public func results(for query: String) -> [ModuleCommand] {
        guard let seconds = Self.parseTimer(query) else { return [] }
        let services = self.services
        return [ModuleCommand(id: "timer-\(seconds)", title: "Capture Area in \(seconds) Seconds", subtitle: "Self-Timer",
                              icon: .symbol("timer", color), action: .run {
            services.afterLauncher { services.coordinator.selfTimer(seconds: seconds) }
            return nil
        })]
    }

    private nonisolated static let timerRegex = try? NSRegularExpression(
        pattern: #"^(?:self[- ]?timer|timer|(?:screenshot|capture|screen ?shot)\s+in)\s+(\d{1,2})\s*(?:s|secs?|seconds?)?$"#)

    nonisolated static func parseTimer(_ query: String) -> Int? {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = timerRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text), let n = Int(text[r]), (1...60).contains(n) else { return nil }
        return n
    }

    private func shortcut(_ a: HotkeyAction) -> String? {
        services.hotkeys.hotkey(for: a)?.display
    }

    private var lastImage: CaptureItem? { services.history.items.first { $0.kind == .image } }

    private func pinLast() -> String? {
        guard let item = lastImage, let img = services.history.image(item) else { return "No screenshot to pin" }
        services.pins.pin(img, scale: CGFloat(item.scale))
        return nil
    }

    private func searchCommand() -> ModuleCommand {
        let count = services.history.items.count
        return ModuleCommand(id: "search", title: "Search Captures", subtitle: count == 1 ? "1 capture" : "\(count) captures",
                             icon: .symbol("photo.on.rectangle.angled", color),
                             keywords: ["screenshot", "capture", "history", "recent", "find", "xshot", "cleanshot", "recordings"],
                             action: .grid(title: "Captures", placeholder: "Search captures: try “gif”, “today” or a size…", columns: 3) { [weak self] in
            self?.historyCommands() ?? []
        })
    }

    private func historyCommands() -> [ModuleCommand] {
        let services = self.services
        let history = services.history
        let now = Date()
        let cal = Calendar.current
        return history.items.map { item in
            let info = fileInfoCache.info(for: item, history: history, now: now)
            let file = info.file
            let kind = Self.kindName(item.kind)
            let size = "\(item.width) × \(item.height)"
            let id = item.id
            var keywords = [kind, item.kind.rawValue, Self.dateText(item.date), size, "\(item.width)", "\(item.height)"]
            if let saved = item.savedURL { keywords.append(saved.deletingPathExtension().lastPathComponent) }
            if item.kind != .image { keywords += ["recording", "movie"] } else { keywords += ["screenshot", "image"] }

            var extras: [ModuleAction] = [
                ModuleAction("Copy", symbol: "doc.on.doc", shortcut: .command("c"), showsOnHover: true) { Self.copy(id, services: services) },
                ModuleAction("Copy File", symbol: "doc.badge.arrow.up", shortcut: ModuleShortcut("c", [.command, .shift])) {
                    guard let it = history.item(id: id) else { return nil }
                    services.clipboard.copyFile(history.shareURL(it))
                    return "Copied file"
                },
            ]
            if item.kind == .image {
                extras.append(ModuleAction("Copy Text", symbol: "text.viewfinder") {
                    guard let it = history.item(id: id), let img = history.image(it) else { return nil }
                    Task { @MainActor in
                        let text = await services.recognizeText(img)
                        if text.isEmpty {
                            services.showHUD("No text found", symbol: "text.magnifyingglass")
                        } else {
                            services.clipboard.copyText(text)
                            services.showHUD("Copied text", symbol: "text.viewfinder")
                        }
                    }
                    return nil
                })
                extras.append(ModuleAction("Pin to Screen", symbol: "pin") {
                    guard let it = history.item(id: id), let img = history.image(it) else { return nil }
                    services.pins.pin(img, scale: CGFloat(it.scale))
                    return nil
                })
            } else if item.kind == .video {
                extras.append(ModuleAction("Edit Video", symbol: "film") {
                    guard let it = history.item(id: id) else { return nil }
                    services.videoEditor.open(it)
                    return nil
                })
            }
            extras.append(ModuleAction("Open in Default App", symbol: "arrow.up.forward.app") {
                guard let it = history.item(id: id) else { return nil }
                NSWorkspace.shared.open(history.shareURL(it))
                return nil
            })
            extras.append(ModuleAction("Show in Finder", symbol: "folder") {
                guard let it = history.item(id: id) else { return nil }
                NSWorkspace.shared.activateFileViewerSelecting([history.shareURL(it)])
                return nil
            })
            extras.append(ModuleAction("Move to Trash", symbol: "trash", isDestructive: true, keepsLauncherOpen: true,
                                       shortcut: .commandDelete, showsOnHover: true) {
                guard let it = history.item(id: id) else { return nil }
                if let saved = it.savedURL, FileManager.default.fileExists(atPath: saved.path) {
                    try? FileManager.default.trashItem(at: saved, resultingItemURL: nil)
                }
                history.delete(it)
                return "Moved to Trash"
            })
            return ModuleCommand(id: "item-\(id.uuidString)", title: Self.tileTime(item.date, now: now, cal: cal),
                                 subtitle: [size, info.size, kind].compactMap { $0 }.joined(separator: " · "),
                                 icon: .preview(file.path, fallback: Self.kindSymbol(item.kind), color),
                                 keywords: keywords,
                                 action: item.kind == .image ? .runInLauncher { Self.open(id, services: services); return nil }
                                     : .run { Self.open(id, services: services); return nil })
                .extraActions(extras)
                .section(Self.sectionTitle(item.date, now: now, cal: cal))
                .badge(item.kind == .image ? nil : kind.uppercased())
                .actionTitle(item.kind == .image ? "Annotate" : item.kind == .video ? "Edit Video" : "Open")
        }
    }

    nonisolated static func fileSize(_ url: URL) -> String? {
        guard let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    nonisolated static func sectionTitle(_ date: Date, now: Date, cal: Calendar) -> String {
        if cal.isDate(date, inSameDayAs: now) { return "Today" }
        let startOfToday = cal.startOfDay(for: now)
        if let startOfYesterday = cal.date(byAdding: .day, value: -1, to: startOfToday), date >= startOfYesterday { return "Yesterday" }
        if let weekAgo = cal.date(byAdding: .day, value: -7, to: startOfToday), date >= weekAgo { return "Previous 7 Days" }
        return date.formatted(.dateTime.month(.wide).year())
    }

    nonisolated static func tileTime(_ date: Date, now: Date, cal: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let startOfToday = cal.startOfDay(for: now)
        if let startOfYesterday = cal.date(byAdding: .day, value: -1, to: startOfToday), date >= startOfYesterday { return time }
        if let weekAgo = cal.date(byAdding: .day, value: -7, to: startOfToday), date >= weekAgo {
            return date.formatted(.dateTime.weekday(.wide)) + ", " + time
        }
        return date.formatted(.dateTime.month(.abbreviated).day()) + ", " + time
    }

    private static func open(_ id: UUID, services: CaptureServices) {
        guard let it = services.history.item(id: id) else { return }
        switch it.kind {
        case .image:
            if let img = services.history.image(it) { services.annotator.open(image: img, item: it) }
        case .video:
            services.videoEditor.open(it)
        case .gif:
            NSWorkspace.shared.open(services.history.shareURL(it))
        }
    }

    private static func copy(_ id: UUID, services: CaptureServices) -> String? {
        guard let it = services.history.item(id: id) else { return nil }
        if it.kind == .image, let img = services.history.image(it) {
            services.clipboard.copy(img)
        } else {
            services.clipboard.copyFile(services.history.shareURL(it))
        }
        return "Copied"
    }

    static func kindName(_ k: CaptureItem.Kind) -> String {
        switch k {
        case .image: return "Screenshot"
        case .video: return "Recording"
        case .gif: return "GIF"
        }
    }

    static func kindSymbol(_ k: CaptureItem.Kind) -> String {
        switch k {
        case .image: return "photo"
        case .video: return "film"
        case .gif: return "photo.stack"
        }
    }

    static func dateText(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .shortened) }

    public func livePills() -> [ModuleLivePill] {
        let flow = services.recordingFlow
        guard flow.isRecording else { return [] }
        let paused = flow.ui.phase == .paused
        return [
            ModuleLivePill(
                id: "capture-recording",
                moduleID: id,
                title: flow.elapsedString,
                subtitle: paused ? "Recording · Paused" : "Recording",
                symbol: "record.circle.fill",
                tint: XCastAccent.recording,
                priority: 100,
                openAction: { [weak self] in
                    guard let self else { return }
                    self.services.context.host.openWorkspace(self.id)
                },
                quickAction: {
                    Task { await flow.stop() }
                    return "Stopping recording"
                },
                quickActionSymbol: "stop.fill",
                quickActionHelp: "Stop Recording"
            )
        ]
    }

    public func workspace() -> ModuleWorkspace? {
        let services = self.services
        return ModuleWorkspace(
            id: id,
            title: "Captures",
            symbol: symbol,
            tint: color,
            subtitle: "Screenshots, recordings, OCR and quick capture tools",
            footerHints: [
                HostedEditor.FooterHint(keys: "⌘,", label: "Settings")
            ],
            makeView: { AnyView(CaptureWorkspaceView(services: services)) }
        )
    }

    public func menuItems() -> [NSMenuItem] {
        guard let menu else { return [] }
        var items: [NSMenuItem] = []
        let flow = services.recordingFlow
        if flow.isRecording {
            let stop = ClosureMenuItem(title: "Stop Recording (\(flow.elapsedString))") { Task { await flow.stop() } }
            stop.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: nil)
            items.append(stop)
        }
        items.append(menu.makeEmbeddedMenuItem())
        return items
    }

    public func settingsView() -> AnyView? {
        AnyView(CaptureSettingsView(settings: services.settings, hotkeys: services.hotkeys))
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.screenRecording, reason: "Take screenshots and record your screen."),
            ModulePermission(.microphone, reason: "Record your voice with screen recordings, when you turn the microphone on.", required: false),
            ModulePermission(.camera, reason: "Show a webcam overlay while recording, when you turn it on.", required: false),
            ModulePermission(.accessibility, reason: "Show keystrokes in recordings and auto-scroll during scrolling capture.", required: false),
        ]
    }
}
