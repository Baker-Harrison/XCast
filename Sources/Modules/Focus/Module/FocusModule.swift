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

    private static let keywords = ["tomato", "tomato 2", "pomodoro", "focus", "timer", "work", "concentrate"]
    private nonisolated static let quickStartRegex = try? NSRegularExpression(
        pattern: #"^(?:start\s+)?(focus|tomato|pomodoro|work|break|short\s+break|long\s+break)\s+(?:for\s+)?(\d{1,3})\s*(?:m|mins?|minutes?)?$"#
    )
    private nonisolated static let goalRegex = try? NSRegularExpression(
        pattern: #"^(?:focus\s+|tomato\s+)?goal[:\s]\s*(.+)$"#,
        options: .caseInsensitive
    )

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
        controller?.teardown()
        controller = nil
    }

    public func commands() -> [ModuleCommand] {
        let m = model
        m.now = Date()
        let kw = Self.keywords
        var list: [ModuleCommand] = []

        if let phase = m.phase {
            var extras: [ModuleAction] = []
            if m.controlsEnabled {
                extras.append(ModuleAction(m.isPaused ? "Resume" : "Pause", symbol: m.isPaused ? "play.fill" : "pause.fill") { [weak self] in self?.togglePause() })
                extras.append(ModuleAction("Add 5 Minutes", symbol: "plus.circle") { [weak self] in self?.model.snoozeFive(); return "Added 5 minutes" })
                extras.append(ModuleAction("Stop", symbol: "stop.fill") { [weak self] in self?.stopTimer() })
            }
            extras.append(ModuleAction("Weekly Focus Stats", symbol: "chart.bar.xaxis") { [weak self] in self?.controller?.showStats(); return nil })
            let caption = phase.title + (m.isPaused ? " · Paused" : m.isOvertime ? " · Over" : "")
            list.append(ModuleCommand(id: "status", title: "Focus Timer", subtitle: m.goal.isEmpty ? m.headerTitle : m.goal,
                                      icon: .symbol(phase.isBreak ? "cup.and.saucer.fill" : "timer", color),
                                      keywords: kw + ["remaining", "time left", "status"],
                                      action: .run { [weak self] in self?.controller?.showTimer(); return nil })
                .accessory(m.headerTitle).extraActions(extras).metric(value: m.bigTime, caption: caption))
        }

        if m.controlsEnabled {
            if m.phase != .tomato {
                list.append(command("start", "Start Focus Session", subtitle: "\(m.tomatoMinutes) minutes",
                                    symbol: "timer", keywords: kw + ["start", "begin"]) { [weak self] in self?.startSession(.tomato, minutes: nil) })
            }
            if m.phase?.isBreak != true {
                list.append(command("break", "Start Break", subtitle: "\(m.shortBreakMinutes) minutes",
                                    symbol: "cup.and.saucer.fill", keywords: kw + ["rest", "pause", "short break"]) { [weak self] in self?.startSession(.shortBreak, minutes: nil) })
                list.append(command("long-break", "Start Long Break", subtitle: "\(m.longBreakMinutes) minutes",
                                    symbol: "sofa.fill", keywords: kw + ["rest", "long"]) { [weak self] in self?.startSession(.longBreak, minutes: nil) })
            }
            if m.phase != nil {
                list.append(command("pause", m.isPaused ? "Resume Focus Timer" : "Pause Focus Timer",
                                    subtitle: m.headerTitle, symbol: m.isPaused ? "play.fill" : "pause.fill",
                                    keywords: kw + ["pause", "resume", "continue", "hold"]) { [weak self] in self?.togglePause() })
                list.append(command("stop", "Stop Focus Timer", subtitle: m.headerTitle, symbol: "stop.fill",
                                    keywords: kw + ["stop", "end", "cancel", "finish"]) { [weak self] in self?.stopTimer() })
                list.append(command("snooze", "Add 5 Minutes to Focus Timer", symbol: "plus.circle.fill",
                                    keywords: kw + ["extend", "snooze", "more", "longer"]) { [weak self] in self?.model.snoozeFive(); return "Added 5 minutes" })
            }
        }

        list.append(command("show", "Show Focus Timer", subtitle: m.headerTitle, symbol: "timer",
                            keywords: kw + ["window", "clock", "open"]) { [weak self] in self?.controller?.showTimer(); return nil })
        list.append(command("stats", "Weekly Focus Stats", subtitle: weekSummary(), symbol: "chart.bar.xaxis",
                            keywords: kw + ["stats", "statistics", "history", "week", "report"]) { [weak self] in self?.controller?.showStats(); return nil })
        list.append(command("blocking", m.blockingEnabled ? "Turn Off Focus Blocking" : "Turn On Focus Blocking",
                            subtitle: "\(m.blockedSites.count) website\(m.blockedSites.count == 1 ? "" : "s"), \(m.blockedApps.count) app\(m.blockedApps.count == 1 ? "" : "s")",
                            symbol: "hand.raised.fill", keywords: kw + ["block", "blocking", "websites", "distractions", "sites"]) { [weak self] in
            guard let self else { return nil }
            self.model.blockingEnabled.toggle()
            return self.model.blockingEnabled ? "Focus blocking on" : "Focus blocking off"
        })
        list.append(command("settings", "Focus Timer Settings", symbol: "gearshape.fill",
                            keywords: kw + ["preferences", "options", "durations"]) { [weak self] in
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
        let time = Date().addingTimeInterval(TimeInterval(minutes * 60)).formatted(date: .omitted, time: .shortened)
        let title = switch activity {
        case .tomato: "Start \(minutes)-Minute Focus Session"
        case .shortBreak: "Start \(minutes)-Minute Break"
        case .longBreak: "Start \(minutes)-Minute Long Break"
        }
        return [command("quick", title, subtitle: "Ends at \(time)",
                        symbol: activity == .tomato ? "timer" : "cup.and.saucer.fill") { [weak self] in self?.startSession(activity, minutes: minutes) }]
    }

    nonisolated static func parseQuickStart(_ query: String) -> (Activity, Int)? {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = quickStartRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let wordRange = Range(match.range(at: 1), in: text),
              let numberRange = Range(match.range(at: 2), in: text),
              let minutes = Int(text[numberRange]) else { return nil }
        let word = text[wordRange]
        let activity: Activity = word.hasPrefix("long") ? .longBreak : word.hasSuffix("break") ? .shortBreak : .tomato
        guard (1...(activity == .tomato ? 180 : 120)).contains(minutes) else { return nil }
        return (activity, minutes)
    }

    nonisolated static func parseGoal(_ query: String) -> String? {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard let regex = goalRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let goal = text[range].trimmingCharacters(in: .whitespaces)
        return goal.isEmpty ? nil : goal
    }

    private func startSession(_ activity: Activity, minutes: Int?) -> String? {
        guard model.controlsEnabled else { return "Sessions follow the clock in Sync to hour mode" }
        let length = minutes ?? model.minutes(for: activity)
        model.start(activity, minutes: length)
        guard model.phase != nil else { return "\(activity.title) skipped" }
        return switch activity {
        case .tomato: "Focusing for \(length) min"
        case .shortBreak: "Break for \(length) min"
        case .longBreak: "Long break for \(length) min"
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
        let mins = done.reduce(0) { $0 + $1.minutes }
        let hours = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
        return "\(done.count) focus session\(done.count == 1 ? "" : "s") this week · \(hours)"
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                         keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

    public func livePills() -> [ModuleLivePill] {
        guard let phase = model.phase else { return [] }
        model.now = Date()
        var quick: (@MainActor @Sendable () -> String?)?
        if model.controlsEnabled {
            quick = { [weak self] in
                self?.model.togglePause()
                return nil
            }
        }
        return [ModuleLivePill(
            id: "focus-active", moduleID: id, title: model.bigTime,
            subtitle: phase.title + (model.isPaused ? " · Paused" : ""),
            symbol: phase.isBreak ? "cup.and.saucer.fill" : "timer",
            tint: phase.isBreak ? XCastAccent.breakTint : XCastAccent.focus, priority: 80,
            openAction: { [weak self] in guard let self else { return }; self.context.host.openWorkspace(self.id) },
            quickAction: quick,
            quickActionSymbol: model.isPaused ? "play.fill" : "pause.fill",
            quickActionHelp: model.isPaused ? "Resume Focus Timer" : "Pause Focus Timer"
        )]
    }

    public func workspace() -> ModuleWorkspace? {
        let model = self.model
        return ModuleWorkspace(
            id: id, title: "Focus Timer", symbol: symbol, tint: XCastAccent.focus,
            subtitle: "Pomodoro sessions, goals, blocking and weekly stats",
            footerHints: [HostedEditor.FooterHint(keys: "⌘,", label: "Settings")],
            onAppear: { model.now = Date() },
            makeView: { AnyView(FocusWorkspaceView(model: model)) }
        )
    }

    public func menuItems() -> [NSMenuItem] { controller.map { [$0.makeEmbeddedMenuItem()] } ?? [] }
    public func settingsView() -> AnyView? { AnyView(FocusSettingsView(model: model)) }
}
