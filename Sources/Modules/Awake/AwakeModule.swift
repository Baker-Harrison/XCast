import AppKit
import Combine
import SwiftUI
import XCastKit

/// Keep Awake (formerly the standalone XAmphetamine app): blocks sleep for a
/// while, while an app runs or a file downloads, or whenever trigger conditions hold.
@MainActor
public final class AwakeModule: XCastModule {
    public let id = "awake"
    public let name = "Keep Awake"
    public let summary = "Keeps your Mac awake for a while, while an app runs or a file downloads, or when triggers match."
    public let symbol = "bolt.fill"
    public let color = Color.orange

    private var status: StatusController?
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()
    private var sleepObserver: NSObjectProtocol?

    private var sessions: SessionManager { .shared }
    private var settings: Settings { .shared }

    public nonisolated init() {}

    // MARK: Lifecycle

    public func start() {
        guard status == nil else { return }
        sessions.recoverClosedDisplayIfNeeded()

        let status = StatusController()
        self.status = status
        sessions.onChange = { [weak self] in self?.status?.refresh() }

        settings.$prefs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] prefs in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.status?.refresh()
                    self.setHotKeyEnabled(prefs.hotkeyEnabled)
                    // Trigger checks only run while triggers are on.
                    if prefs.triggersEnabled {
                        TriggerEngine.shared.startMonitoring()
                    } else if TriggerEngine.shared.isMonitoring {
                        TriggerEngine.shared.stopMonitoring()
                        TriggerEngine.shared.evaluate()
                    }
                }
            }
            .store(in: &cancellables)

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if Settings.shared.prefs.endSessionOnSleep {
                    SessionManager.shared.end(reason: "Your Mac went to sleep.")
                }
            }
        }

        if settings.prefs.startSessionAtLaunch && !sessions.isActive {
            sessions.startDefault()
        }
    }

    public func stop() {
        guard status != nil else { return }
        // Also restores normal lid-close sleep if a session had turned it off.
        sessions.end(reason: nil, notify: false)
        TriggerEngine.shared.stopMonitoring()
        cancellables.removeAll()
        hotKey = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        sessions.onChange = nil
        status?.teardown()
        status = nil
    }

    private func setHotKeyEnabled(_ enabled: Bool) {
        if enabled, hotKey == nil {
            hotKey = HotKey(combo: AwakeHotKey.combo) { [weak self] in
                MainActor.assumeIsolated { self?.status?.toggleSession() }
            }
            if hotKey == nil { NSLog("XCast Keep Awake: could not register \(AwakeHotKey.displayString)") }
        } else if !enabled {
            hotKey = nil
        }
    }

    // MARK: Launcher

    public func commands() -> [ModuleCommand] {
        var list: [ModuleCommand] = []
        let keywords = ["awake", "caffeinate", "amphetamine", "sleep", "insomnia", "coffee"]

        if let s = sessions.session {
            var subtitle = s.kind.title
            if let remaining = s.remaining { subtitle += " · \(Fmt.duration(remaining)) left" }
            list.append(command("toggle", "End Keep Awake Session", subtitle: subtitle, symbol: "bolt.slash.fill",
                                keywords: keywords + ["stop", "end"], accessory: "Active") { [weak self] in
                self?.status?.toggleSession()
                return "Your Mac can sleep again"
            })
            if s.endDate != nil {
                list.append(ModuleCommand(id: "extend", title: "Extend Keep Awake Session", subtitle: subtitle,
                                          symbol: "plus.circle.fill", color: color, keywords: keywords + ["more", "longer"],
                                          action: .list(title: "Extend Session", placeholder: "Extend by…") { [weak self] in
                    guard let self else { return [] }
                    return [15, 30, 60, 120].map { minutes in
                        self.command("extend-\(minutes)", "Extend by \(Fmt.duration(Double(minutes) * 60))",
                                     symbol: "plus.circle") {
                            SessionManager.shared.extend(by: Double(minutes) * 60)
                            return "Extended by \(Fmt.duration(Double(minutes) * 60))"
                        }
                    }
                }))
            }
        } else {
            let def = settings.defaultSessionKind
            list.append(command("toggle", "Keep Mac Awake", subtitle: def.title, symbol: "bolt.fill",
                                keywords: keywords + ["start"]) {
                SessionManager.shared.startDefault()
                return "Keeping your Mac awake"
            })
        }

        list.append(ModuleCommand(id: "for", title: "Keep Mac Awake For…", subtitle: "Pick a duration or a time",
                                  symbol: "timer", color: color, keywords: keywords + ["duration", "until", "timer"],
                                  action: .list(title: "Keep Awake For", placeholder: "Search durations…") { [weak self] in
            self?.durationCommands() ?? []
        }))
        list.append(ModuleCommand(id: "while-app", title: "Keep Mac Awake While App Is Running",
                                  symbol: "app.badge.checkmark", color: color, keywords: keywords,
                                  action: .list(title: "While App Is Running", placeholder: "Search running apps…") { [weak self] in
            self?.runningAppCommands() ?? []
        }))
        list.append(command("while-download", "Keep Mac Awake Until Download Finishes", symbol: "arrow.down.circle.fill",
                            keywords: keywords + ["download", "file"]) { [weak self] in
            self?.status?.whileDownloading()
            return nil
        })
        list.append(command("sleep-display", "Sleep Display Now", subtitle: "Keep Awake", symbol: "display",
                            keywords: ["screen", "monitor", "off"]) {
            DisplayControl.sleepDisplayNow()
            return nil
        })
        let triggersOn = settings.prefs.triggersEnabled
        list.append(command("triggers", triggersOn ? "Turn Off Keep Awake Triggers" : "Turn On Keep Awake Triggers",
                            subtitle: "\(settings.prefs.triggers.count) trigger\(settings.prefs.triggers.count == 1 ? "" : "s")",
                            symbol: "bolt.badge.automatic.fill", keywords: keywords + ["automatic", "trigger"]) {
            Settings.shared.prefs.triggersEnabled.toggle()
            TriggerEngine.shared.evaluate()
            return Settings.shared.prefs.triggersEnabled ? "Triggers on" : "Triggers off"
        })
        list.append(command("settings", "Keep Awake Settings", symbol: "gearshape.fill",
                            keywords: keywords + ["preferences", "options"]) { [weak self] in
            self?.openSettings()
            return nil
        })
        return list
    }

    /// "awake 2h", "caffeinate 45", "keep awake for 1.5 hours"…
    public func results(for query: String) -> [ModuleCommand] {
        guard let seconds = Self.parseDuration(query) else { return [] }
        let label = Fmt.duration(seconds)
        return [command("quick", "Keep Mac Awake for \(label)", subtitle: "Ends at \(Fmt.dateTime(Date().addingTimeInterval(seconds)))",
                        symbol: "bolt.fill") {
            SessionManager.shared.start(.duration(seconds))
            return "Keeping your Mac awake for \(label)"
        }]
    }

    nonisolated static func parseDuration(_ query: String) -> TimeInterval? {
        let pattern = #"^(?:keep\s+)?(?:awake|caffeinate|amphetamine|coffee)\s+(?:for\s+)?(\d+(?:\.\d+)?)\s*(s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?)?$"#
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let number = Double(text[numberRange]), number > 0 else { return nil }
        let unit = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? "m"
        let multiplier: Double = unit.hasPrefix("h") ? 3600 : unit.hasPrefix("s") ? 1 : 60
        let seconds = number * multiplier
        return seconds <= 7 * 86400 ? seconds : nil
    }

    private func durationCommands() -> [ModuleCommand] {
        var list = [command("indefinitely", "Indefinitely", symbol: "infinity") {
            SessionManager.shared.start(.indefinite)
            return "Keeping your Mac awake"
        }]
        for minutes in [15, 30, 45, 60, 120, 180, 240, 480, 720] {
            let seconds = Double(minutes) * 60
            list.append(command("for-\(minutes)", Fmt.duration(seconds), subtitle: "Until \(Fmt.dateTime(Date().addingTimeInterval(seconds)))",
                                symbol: "clock") {
                SessionManager.shared.start(.duration(seconds))
                return "Keeping your Mac awake for \(Fmt.duration(seconds))"
            })
        }
        list.append(command("custom", "Custom Duration…", symbol: "slider.horizontal.3") { [weak self] in
            self?.status?.customDuration()
            return nil
        })
        list.append(command("until", "Until a Specific Time…", symbol: "calendar.badge.clock") { [weak self] in
            self?.status?.untilTime()
            return nil
        })
        return list
    }

    private func runningAppCommands() -> [ModuleCommand] {
        SystemProbe.userApps().compactMap { app in
            guard let bundleID = app.bundleIdentifier else { return nil }
            let name = app.localizedName ?? bundleID
            return ModuleCommand(id: "app-\(bundleID)", title: name, subtitle: "Keep awake while it runs",
                                 symbol: "app", color: color, iconPath: app.bundleURL?.path,
                                 action: .run {
                SessionManager.shared.start(.whileApp(bundleID: bundleID, name: name))
                return "Keeping your Mac awake while \(name) runs"
            })
        }
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], accessory: String? = nil,
                         run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, symbol: symbol, color: color,
                      keywords: keywords, accessory: accessory, action: .run(run))
    }

    // MARK: Menu and settings

    public func menuItems() -> [NSMenuItem] {
        guard let status else { return [] }
        return [status.makeEmbeddedMenuItem()]
    }

    public func settingsView() -> AnyView? {
        AnyView(AwakeSettingsView())
    }

    public var permissions: [ModulePermission] {
        [
            ModulePermission(.notifications, reason: "Tell you when a session starts, is about to end, or ends.", required: false),
            ModulePermission(.location, reason: "Read the Wi-Fi network name for Wi-Fi triggers.", required: false),
        ]
    }
}
