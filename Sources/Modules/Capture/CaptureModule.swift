import AppKit
import SwiftUI
import XCastKit

/// Capture (formerly the standalone XShot app): screenshots, screen and GIF recording,
/// annotation, pinning, scrolling capture, OCR and a capture history.
@MainActor
public final class CaptureModule: XCastModule {
    public let id = "capture"
    public let name = "Capture"
    public let summary = "Screenshots, screen and GIF recordings, annotation, pins, scrolling capture and text recognition."
    public let symbol = "camera.viewfinder"
    public let color = Color.pink

    private var started = false
    private var menu: CaptureMenu?
    private var recordingStatus: RecordingStatus?

    public init() {}

    // MARK: Lifecycle

    public func start() {
        guard !started else { return }
        started = true
        Prefs.migrateLegacyDefaults()
        Prefs.registerDefaults()
        if !Prefs.keepHistory { History.shared.clear() }

        menu = CaptureMenu()
        recordingStatus = RecordingStatus()
        RecordingFlow.shared.onStateChange = { [weak self] _ in self?.recordingStatus?.refresh() }

        if Prefs.useSystemShortcuts { SystemShortcuts.apply(takeOver: true) }
        HotkeyManager.shared.handler = { CaptureActions.perform($0) }
        HotkeyManager.shared.isActive = true
        HotkeyManager.shared.reload()
    }

    public func stop() {
        guard started else { return }
        started = false

        HotkeyManager.shared.isActive = false
        HotkeyManager.shared.unregisterAll()
        HotkeyManager.shared.handler = nil
        // Give ⌘⇧3/4/5 back to macOS while Capture isn't running.
        if Prefs.useSystemShortcuts { SystemShortcuts.apply(takeOver: false) }

        RecordingFlow.shared.onStateChange = nil
        RecordingFlow.shared.cancel()
        ScrollingCapture.current?.cancel()
        SelectionController.active?.finish(nil)
        AllInOne.close()
        QuickAccess.shared.closeAll()
        PinWindow.all.forEach { $0.closePin() }
        Annotator.closeAll()
        VideoEditor.windows.forEach { $0.close() }
        HistoryWindow.window?.close()
        if DesktopIcons.shared.hidden { DesktopIcons.shared.show() }

        Clipboard.resolvePromises()
        History.shared.flushWrites()

        recordingStatus?.teardown()
        recordingStatus = nil
        menu = nil
    }

    // MARK: Launcher

    public func commands() -> [ModuleCommand] {
        let base = ["screenshot", "capture", "xshot", "cleanshot", "screen shot", "snap", "grab"]
        var list: [ModuleCommand] = []
        func action(_ a: HotkeyAction, _ title: String? = nil, symbol: String, subtitle: String? = nil, keywords: [String] = [],
                    extras: [ModuleAction] = []) {
            list.append(ModuleCommand(id: a.rawValue, title: title ?? a.title, subtitle: subtitle, symbol: symbol, color: color,
                                      keywords: base + keywords, accessory: shortcut(a), action: .run {
                CaptureActions.performFromLauncher(a)
                return nil
            }, extraActions: extras))
        }

        let flow = RecordingFlow.shared
        if flow.isRecording {
            let paused = flow.ui.phase == .paused
            list.append(ModuleCommand(
                id: "stop-recording", title: "Stop Recording", subtitle: paused ? "Paused" : "Recording",
                symbol: "stop.circle.fill", color: .red, keywords: base + ["record", "recording", "stop", "finish", "video", "gif"],
                accessory: shortcut(.recordVideo),
                action: .run { Task { await RecordingFlow.shared.stop() }; return nil },
                extraActions: [
                    ModuleAction(paused ? "Resume Recording" : "Pause Recording", symbol: paused ? "play.fill" : "pause.fill") {
                        RecordingFlow.shared.togglePause(); return nil
                    },
                    ModuleAction("Restart Recording", symbol: "arrow.counterclockwise") { RecordingFlow.shared.restart(); return nil },
                    ModuleAction("Discard Recording", symbol: "trash") { RecordingFlow.shared.cancel(); return "Recording discarded" },
                ],
                display: .metric(value: flow.elapsedString, caption: paused ? "Recording paused" : "Recording")))
        }

        action(.captureArea, symbol: "rectangle.dashed", keywords: ["area", "region", "selection", "crop"])
        action(.captureWindow, symbol: "macwindow", keywords: ["window", "app"])
        action(.captureFullscreen, symbol: "display", keywords: ["fullscreen", "full screen", "whole screen", "display"])
        action(.capturePrevious, symbol: "arrow.clockwise.square", keywords: ["previous", "last", "again", "repeat"])
        action(.selfTimer, symbol: "timer", subtitle: "\(Prefs.timerSeconds) seconds", keywords: ["timer", "delay", "countdown", "self timer"],
               extras: [3, 5, 10].map { s in
                   ModuleAction("Self-Timer: \(s) Seconds", symbol: "timer") {
                       CaptureActions.afterLauncher { Capture.shared.selfTimer(seconds: s) }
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
                                  symbol: "pin.fill", color: color, keywords: base + ["pin", "float", "on top", "last", "recent"],
                                  action: .run { [weak self] in self?.pinLast() }))
        action(.history, symbol: "clock.arrow.circlepath", keywords: ["history", "recent", "captures", "library", "screenshots"])
        list.append(searchCommand())
        action(.toggleDesktopIcons, symbol: DesktopIcons.shared.hidden ? "eye" : "eye.slash",
               subtitle: DesktopIcons.shared.hidden ? "Desktop icons are hidden" : "Desktop icons are showing",
               keywords: ["desktop", "icons", "hide", "show", "clean", "presentation"])
        action(.annotateClipboard, symbol: "doc.on.clipboard", keywords: ["annotate", "markup", "edit", "clipboard", "paste"])
        action(.pinClipboard, symbol: "pin", keywords: ["pin", "clipboard", "float"])
        list.append(ModuleCommand(id: "open-image", title: "Annotate Image File…", subtitle: "Open an image in the annotation editor",
                                  symbol: "pencil.and.outline", color: color, keywords: base + ["annotate", "markup", "edit", "open", "file", "image"],
                                  action: .run { Capture.shared.openImageFile(); return nil }))
        if !PinWindow.all.isEmpty {
            list.append(ModuleCommand(id: "unlock-pins", title: "Unlock Pinned Images", symbol: "lock.open", color: color,
                                      keywords: base + ["pin", "unlock", "click through"],
                                      action: .run { PinWindow.unlockAll(); return "Pinned images unlocked" }))
            list.append(ModuleCommand(id: "close-pins", title: "Close All Pinned Images", subtitle: "\(PinWindow.all.count) pinned",
                                      symbol: "pin.slash", color: color, keywords: base + ["pin", "close", "unpin", "remove"],
                                      action: .run { PinWindow.all.forEach { $0.closePin() }; return "Closed pinned images" }))
        }
        list.append(ModuleCommand(id: "settings", title: "Capture Settings", symbol: "gearshape.fill", color: color,
                                  keywords: base + ["preferences", "options", "shortcuts"],
                                  action: .run { [weak self] in self?.openSettings(); return nil }))
        return list
    }

    /// "timer 10", "self-timer 3s", "screenshot in 5 seconds"
    public func results(for query: String) -> [ModuleCommand] {
        guard let seconds = Self.parseTimer(query) else { return [] }
        return [ModuleCommand(id: "timer-\(seconds)", title: "Capture Area in \(seconds) Seconds", subtitle: "Self-Timer",
                              symbol: "timer", color: color, action: .run {
            CaptureActions.afterLauncher { Capture.shared.selfTimer(seconds: seconds) }
            return nil
        })]
    }

    nonisolated static func parseTimer(_ query: String) -> Int? {
        let pattern = #"^(?:self[- ]?timer|timer|(?:screenshot|capture|screen ?shot)\s+in)\s+(\d{1,2})\s*(?:s|secs?|seconds?)?$"#
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text), let n = Int(text[r]), (1...60).contains(n) else { return nil }
        return n
    }

    private func shortcut(_ a: HotkeyAction) -> String? {
        HotkeyManager.shared.hotkey(for: a)?.display
    }

    private var lastImage: CaptureItem? { History.shared.items.first { $0.kind == .image } }

    private func pinLast() -> String? {
        guard let item = lastImage, let img = History.shared.image(item) else { return "No screenshot to pin" }
        PinWindow.pin(img, scale: CGFloat(item.scale))
        return nil
    }

    // MARK: Search Captures

    private func searchCommand() -> ModuleCommand {
        let count = History.shared.items.count
        return ModuleCommand(id: "search", title: "Search Captures", subtitle: count == 1 ? "1 capture" : "\(count) captures",
                             symbol: "photo.on.rectangle.angled", color: color,
                             keywords: ["screenshot", "capture", "history", "recent", "find", "xshot", "cleanshot", "recordings"],
                             action: .grid(title: "Captures", placeholder: "Search captures: try “gif”, “today” or a size…", columns: 3) { [weak self] in
            self?.historyCommands() ?? []
        })
    }

    /// Every capture as a grid tile, newest first, grouped by day.
    private func historyCommands() -> [ModuleCommand] {
        let history = History.shared
        let now = Date()
        let cal = Calendar.current
        return history.items.map { item in
            let file = (item.savedURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? history.url(item))
            let kind = Self.kindName(item.kind)
            let size = "\(item.width) × \(item.height)"
            let id = item.id
            var keywords = [kind, item.kind.rawValue, Self.dateText(item.date), size, "\(item.width)", "\(item.height)"]
            if let saved = item.savedURL { keywords.append(saved.deletingPathExtension().lastPathComponent) }
            if item.kind != .image { keywords += ["recording", "movie"] } else { keywords += ["screenshot", "image"] }

            var extras: [ModuleAction] = [
                ModuleAction("Copy", symbol: "doc.on.doc", shortcut: .command("c"), showsOnHover: true) { Self.copy(id) },
                ModuleAction("Copy File", symbol: "doc.badge.arrow.up", shortcut: ModuleShortcut("c", [.command, .shift])) {
                    guard let it = History.shared.item(id: id) else { return nil }
                    Clipboard.copyFile(History.shared.shareURL(it))
                    return "Copied file"
                },
            ]
            if item.kind == .image {
                extras.append(ModuleAction("Copy Text", symbol: "text.viewfinder") {
                    guard let it = History.shared.item(id: id), let img = History.shared.image(it) else { return nil }
                    Task { @MainActor in
                        let text = await OCR.recognize(img)
                        if text.isEmpty {
                            Toast.show("No text found", symbol: "text.magnifyingglass")
                        } else {
                            Clipboard.copyText(text)
                            Toast.show("Copied text", symbol: "text.viewfinder")
                        }
                    }
                    return nil
                })
                extras.append(ModuleAction("Pin to Screen", symbol: "pin") {
                    guard let it = History.shared.item(id: id), let img = History.shared.image(it) else { return nil }
                    PinWindow.pin(img, scale: CGFloat(it.scale))
                    return nil
                })
            } else if item.kind == .video {
                extras.append(ModuleAction("Edit Video", symbol: "film") {
                    guard let it = History.shared.item(id: id) else { return nil }
                    VideoEditor.open(it)
                    return nil
                })
            }
            extras.append(ModuleAction("Open in Default App", symbol: "arrow.up.forward.app") {
                guard let it = History.shared.item(id: id) else { return nil }
                NSWorkspace.shared.open(History.shared.shareURL(it))
                return nil
            })
            extras.append(ModuleAction("Show in Finder", symbol: "folder") {
                guard let it = History.shared.item(id: id) else { return nil }
                NSWorkspace.shared.activateFileViewerSelecting([History.shared.shareURL(it)])
                return nil
            })
            extras.append(ModuleAction("Move to Trash", symbol: "trash", isDestructive: true, keepsLauncherOpen: true,
                                       shortcut: .commandDelete, showsOnHover: true) {
                guard let it = History.shared.item(id: id) else { return nil }
                // The saved copy goes to the Trash (recoverable); XCast's own copy is removed.
                if let saved = it.savedURL, FileManager.default.fileExists(atPath: saved.path) {
                    try? FileManager.default.trashItem(at: saved, resultingItemURL: nil)
                }
                History.shared.delete(it)
                return "Moved to Trash"
            })
            return ModuleCommand(id: "item-\(id.uuidString)", title: Self.tileTime(item.date, now: now, cal: cal),
                                 subtitle: [size, Self.fileSize(file), kind].compactMap { $0 }.joined(separator: " · "),
                                 symbol: Self.kindSymbol(item.kind), color: color,
                                 keywords: keywords,
                                 action: item.kind == .image ? .runInLauncher { Self.open(id); return nil } : .run { Self.open(id); return nil },
                                 extraActions: extras, previewPath: file.path,
                                 section: Self.sectionTitle(item.date, now: now, cal: cal),
                                 badge: item.kind == .image ? nil : kind.uppercased(),
                                 actionTitle: item.kind == .image ? "Annotate" : item.kind == .video ? "Edit Video" : "Open")
        }
    }

    nonisolated static func fileSize(_ url: URL) -> String? {
        guard let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// Today, Yesterday, Previous 7 Days, then month by month.
    nonisolated static func sectionTitle(_ date: Date, now: Date, cal: Calendar) -> String {
        if cal.isDate(date, inSameDayAs: now) { return "Today" }
        let startOfToday = cal.startOfDay(for: now)
        if let startOfYesterday = cal.date(byAdding: .day, value: -1, to: startOfToday), date >= startOfYesterday { return "Yesterday" }
        if let weekAgo = cal.date(byAdding: .day, value: -7, to: startOfToday), date >= weekAgo { return "Previous 7 Days" }
        return date.formatted(.dateTime.month(.wide).year())
    }

    /// The time for today and yesterday, the weekday this week, the date before that.
    nonisolated static func tileTime(_ date: Date, now: Date, cal: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let startOfToday = cal.startOfDay(for: now)
        if let startOfYesterday = cal.date(byAdding: .day, value: -1, to: startOfToday), date >= startOfYesterday { return time }
        if let weekAgo = cal.date(byAdding: .day, value: -7, to: startOfToday), date >= weekAgo {
            return date.formatted(.dateTime.weekday(.wide)) + ", " + time
        }
        return date.formatted(.dateTime.month(.abbreviated).day()) + ", " + time
    }

    private static func open(_ id: UUID) {
        guard let it = History.shared.item(id: id) else { return }
        switch it.kind {
        case .image:
            if let img = History.shared.image(it) { Annotator.open(image: img, item: it) }
        case .video:
            VideoEditor.open(it)
        case .gif:
            NSWorkspace.shared.open(History.shared.shareURL(it))
        }
    }

    private static func copy(_ id: UUID) -> String? {
        guard let it = History.shared.item(id: id) else { return nil }
        if it.kind == .image, let img = History.shared.image(it) {
            Clipboard.copy(img)
        } else {
            Clipboard.copyFile(History.shared.shareURL(it))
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

    // MARK: Menu, settings, permissions

    public func menuItems() -> [NSMenuItem] {
        guard let menu else { return [] }
        var items: [NSMenuItem] = []
        let flow = RecordingFlow.shared
        if flow.isRecording {
            let stop = ClosureMenuItem(title: "Stop Recording (\(flow.elapsedString))") { Task { await RecordingFlow.shared.stop() } }
            stop.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: nil)
            items.append(stop)
        }
        items.append(menu.makeEmbeddedMenuItem())
        return items
    }

    public func settingsView() -> AnyView? {
        AnyView(CaptureSettingsView())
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

/// Runs a capture action from a shortcut, a menu or the launcher.
@MainActor
enum CaptureActions {
    static func perform(_ a: HotkeyAction) {
        switch a {
        case .allInOne: AllInOne.toggle()
        case .captureArea: Capture.shared.captureArea()
        case .capturePrevious: Capture.shared.capturePrevious()
        case .captureFullscreen: Capture.shared.captureFullscreen()
        case .captureWindow: Capture.shared.captureWindow()
        case .selfTimer: Capture.shared.selfTimer()
        case .scrolling: Capture.shared.scrollingCapture()
        case .ocr: Capture.shared.captureText()
        case .recordVideo: RecordingFlow.shared.toggle(gif: false)
        case .recordGIF: RecordingFlow.shared.toggle(gif: true)
        case .toggleDesktopIcons: DesktopIcons.shared.toggle()
        case .history: HistoryWindow.show()
        case .annotateClipboard: Capture.shared.annotateClipboard()
        case .pinClipboard: Capture.shared.pinClipboard()
        }
    }

    /// The launcher has just been ordered out; wait until it is gone from the screen
    /// so it never shows up in a screenshot or selection overlay.
    static func performFromLauncher(_ a: HotkeyAction) {
        afterLauncher { perform(a) }
    }

    static func afterLauncher(_ work: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            work()
        }
    }
}
