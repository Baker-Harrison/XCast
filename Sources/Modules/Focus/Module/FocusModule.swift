import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class FocusModule: XCastModule {
    public let id = "focus"
    public let name = "Focus Timer"
    public let summary = "A pomodoro timer: focus sessions and breaks, a menu bar countdown, weekly stats and distraction blocking."
    public let symbol = "timer"
    public let color = Color.red

    let context: ModuleContext
    let model: FocusModel
    private(set) var controller: FocusController?

    public convenience init(context: ModuleContext) {
        self.init(context: context, model: FocusModel(defaults: context.preferences,
                                                      storage: FocusStorage(supportDirectory: context.supportDirectory),
                                                      migratesLegacySettings: context.preferences.isStandard))
    }

    init(context: ModuleContext, model: FocusModel) {
        self.context = context
        self.model = model
    }

    public func start() {
        guard controller == nil else { return }
        controller = FocusController(model: model, host: context.host, moduleID: id)
    }

    public func stop() {
        guard let controller else { return }
        controller.teardown()
        self.controller = nil
    }

    private static let keywords = ["tomato", "tomato 2", "pomodoro", "focus", "timer", "work", "concentrate"]

    public func commands() -> [ModuleCommand] {
        let m = model
        m.now = Date()
        let keywords = Self.keywords
        var list: [ModuleCommand] = []

        if let phase = m.phase {
            var extras: [ModuleAction] = []
            if m.controlsEnabled {
                extras.append(ModuleAction(m.isPaused ? "Resume" : "Pause", symbol: m.isPaused ? "play.fill" : "pause.fill") { [weak self] in
                    self?.togglePause()
                })
                extras.append(ModuleAction("Add 5 Minutes", symbol: "plus.circle") { [weak self] in
                    self?.model.snoozeFive()
                    return "Added 5 minutes"
                })
                extras.append(ModuleAction("Stop", symbol: "stop.fill") { [weak self] in self?.stopTimer() })
            }
            extras.append(ModuleAction("Weekly Focus Stats", symbol: "chart.bar.xaxis") { [weak self] in
                self?.controller?.showStats()
                return nil
            })
            var caption = phase.title
            if m.isPaused { caption += " · Paused" } else if m.isOvertime { caption += " · Over" }
            list.append(ModuleCommand(id: "status", title: "Focus Timer", subtitle: m.goal.isEmpty ? m.headerTitle : m.goal,
                                      icon: .symbol(phase.isBreak ? "cup.and.saucer.fill" : "timer", color),
                                      keywords: keywords + ["remaining", "time left", "status"],
                                      action: .run { [weak self] in self?.controller?.showTimer(); return nil })
                .accessory(m.headerTitle)
                .extraActions(extras)
                .metric(value: m.bigTime, caption: caption))
        }

        if m.controlsEnabled {
            if m.phase != .tomato {
                list.append(command("start", "Start Focus Session", subtitle: "\(m.tomatoMinutes) minutes",
                                    symbol: "timer", keywords: keywords + ["start", "begin"]) { [weak self] in
                    self?.startSession(.tomato, minutes: nil)
                })
            }
            if m.phase?.isBreak != true {
                list.append(command("break", "Start Break", subtitle: "\(m.shortBreakMinutes) minutes",
                                    symbol: "cup.and.saucer.fill", keywords: keywords + ["rest", "pause", "short break"]) { [weak self] in
                    self?.startSession(.shortBreak, minutes: nil)
                })
                list.append(command("long-break", "Start Long Break", subtitle: "\(m.longBreakMinutes) minutes",
                                    symbol: "sofa.fill", keywords: keywords + ["rest", "long"]) { [weak self] in
                    self?.startSession(.longBreak, minutes: nil)
                })
            }
            if m.phase != nil {
                list.append(command("pause", m.isPaused ? "Resume Focus Timer" : "Pause Focus Timer",
                                    subtitle: m.headerTitle, symbol: m.isPaused ? "play.fill" : "pause.fill",
                                    keywords: keywords + ["pause", "resume", "continue", "hold"]) { [weak self] in
                    self?.togglePause()
                })
                list.append(command("stop", "Stop Focus Timer", subtitle: m.headerTitle, symbol: "stop.fill",
                                    keywords: keywords + ["stop", "end", "cancel", "finish"]) { [weak self] in
                    self?.stopTimer()
                })
                list.append(command("snooze", "Add 5 Minutes to Focus Timer", symbol: "plus.circle.fill",
                                    keywords: keywords + ["extend", "snooze", "more", "longer"]) { [weak self] in
                    self?.model.snoozeFive()
                    return "Added 5 minutes"
                })
            }
        }

        list.append(command("show", "Show Focus Timer", subtitle: m.headerTitle, symbol: "timer",
                            keywords: keywords + ["window", "clock", "open"]) { [weak self] in
            self?.controller?.showTimer()
            return nil
        })
        list.append(command("stats", "Weekly Focus Stats", subtitle: weekSummary(), symbol: "chart.bar.xaxis",
                            keywords: keywords + ["stats", "statistics", "history", "week", "report"]) { [weak self] in
            self?.controller?.showStats()
            return nil
        })
        list.append(command("blocking", m.blockingEnabled ? "Turn Off Focus Blocking" : "Turn On Focus Blocking",
                            subtitle: "\(m.blockedSites.count) website\(m.blockedSites.count == 1 ? "" : "s"), \(m.blockedApps.count) app\(m.blockedApps.count == 1 ? "" : "s")",
                            symbol: "hand.raised.fill",
                            keywords: keywords + ["block", "blocking", "websites", "distractions", "sites"]) { [weak self] in
            guard let self else { return nil }
            self.model.blockingEnabled.toggle()
            return self.model.blockingEnabled ? "Focus blocking on" : "Focus blocking off"
        })
        list.append(command("settings", "Focus Timer Settings", symbol: "gearshape.fill",
                            keywords: keywords + ["preferences", "options", "durations"]) { [weak self] in
            guard let self else { return nil }
            self.context.host.openSettings(self.id)
            return nil
        })
        return list
    }

    public func results(for query: String) -> [ModuleCommand] {
        if let goal = Self.parseGoal(query) {
            return [command("set-goal", "Set Focus Goal", subtitle: goal, symbol: "target") { [weak self] in
                self?.model.goal = goal
                return "Goal set"
            }]
        }
        guard model.controlsEnabled, let (activity, minutes) = Self.parseQuickStart(query) else { return [] }
        let ends = Date().addingTimeInterval(TimeInterval(minutes * 60))
        let time = ends.formatted(date: .omitted, time: .shortened)
        let title: String
        switch activity {
        case .tomato: title = "Start \(minutes)-Minute Focus Session"
        case .shortBreak: title = "Start \(minutes)-Minute Break"
        case .longBreak: title = "Start \(minutes)-Minute Long Break"
        }
        return [command("quick", title, subtitle: "Ends at \(time)",
                        symbol: activity == .tomato ? "timer" : "cup.and.saucer.fill") { [weak self] in
            self?.startSession(activity, minutes: minutes)
        }]
    }

    nonisolated static func parseQuickStart(_ query: String) -> (Activity, Int)? {
        let pattern = #"^(?:start\s+)?(focus|tomato|pomodoro|work|break|short\s+break|long\s+break)\s+(?:for\s+)?(\d{1,3})\s*(?:m|mins?|minutes?)?$"#
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let wordRange = Range(match.range(at: 1), in: text),
            let numberRange = Range(match.range(at: 2), in: text),
            let minutes = Int(text[numberRange]) else { return nil }
        let word = text[wordRange]
        let activity: Activity = word.hasPrefix("long") ? .longBreak : word.hasSuffix("break") ? .shortBreak : .tomato
        let limit = activity == .tomato ? 180 : 120
        guard (1...limit).contains(minutes) else { return nil }
        return (activity, minutes)
    }

    nonisolated static func parseGoal(_ query: String) -> String? {
        let pattern = #"^(?:focus\s+|tomato\s+)?goal[:\s]\s*(.+)$"#
        let text = query.trimmingCharacters(in: .whitespaces)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range(at: 1), in: text) else { return nil }
        let goal = text[range].trimmingCharacters(in: .whitespaces)
        return goal.isEmpty ? nil : goal
    }

    private func startSession(_ activity: Activity, minutes: Int?) -> String? {
        guard model.controlsEnabled else { return "Sessions follow the clock in Sync to hour mode" }
        let length = minutes ?? model.minutes(for: activity)
        model.start(activity, minutes: length)
        if model.phase == nil { return "\(activity.title) skipped" }
        switch activity {
        case .tomato: return "Focusing for \(length) min"
        case .shortBreak: return "Break for \(length) min"
        case .longBreak: return "Long break for \(length) min"
        }
    }

    private func togglePause() -> String? {
        model.togglePause()
        return model.isPaused ? "Focus Timer paused" : "Focus Timer resumed"
    }

    private func stopTimer() -> String? {
        let was = model.phase
        model.stop()
        return was?.isBreak == true ? "Break stopped" : "Focus session stopped"
    }

    private func weekSummary() -> String {
        let monday = WeekMath.monday(of: Date())
        let done = model.sessions.filter { $0.kind == .tomato && $0.start >= monday }
        let minutes = done.reduce(0) { $0 + $1.minutes }
        let hours = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        return "\(done.count) focus session\(done.count == 1 ? "" : "s") this week · \(hours)"
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

    public func livePills() -> [ModuleLivePill] {
        guard let phase = model.phase else { return [] }
        model.now = Date()
        let tint = phase.isBreak ? XCastAccent.breakTint : XCastAccent.focus
        var subtitle = phase.title
        if model.isPaused { subtitle += " · Paused" }
        let quickAction: (@MainActor () -> String?)?
        if model.controlsEnabled {
            quickAction = { [weak self] in self?.togglePause() }
        } else {
            quickAction = nil
        }
        return [
            ModuleLivePill(
                id: "focus-active",
                moduleID: id,
                title: model.bigTime,
                subtitle: subtitle,
                symbol: phase.isBreak ? "cup.and.saucer.fill" : "timer",
                tint: tint,
                priority: 80,
                openAction: { [weak self] in
                    guard let self else { return }
                    self.context.host.openWorkspace(self.id)
                },
                quickAction: quickAction,
                quickActionSymbol: model.isPaused ? "play.fill" : "pause.fill",
                quickActionHelp: model.isPaused ? "Resume Focus Timer" : "Pause Focus Timer"
            )
        ]
    }

    public func workspace() -> ModuleWorkspace? {
        let model = self.model
        return ModuleWorkspace(
            id: id,
            title: "Focus Timer",
            symbol: symbol,
            tint: XCastAccent.focus,
            subtitle: "Pomodoro sessions, goals, blocking and weekly stats",
            footerHints: [
                HostedEditor.FooterHint(keys: "⌘,", label: "Settings")
            ],
            onAppear: { model.now = Date() },
            makeView: { AnyView(FocusWorkspaceView(model: model)) }
        )
    }

    public func menuItems() -> [NSMenuItem] {
        guard let controller else { return [] }
        return [controller.makeEmbeddedMenuItem()]
    }

    public func settingsView() -> AnyView? {
        AnyView(FocusSettingsView(model: model))
    }
}
