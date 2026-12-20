import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class FocusModule: XCastModule {
    public let id = "focus", name = "Focus Timer", symbol = "timer", color = Color.red
    public let summary = "A pomodoro timer: focus sessions and breaks, a menu bar countdown, weekly stats and distraction blocking."

    let context: ModuleContext, model: FocusModel
    private(set) var controller: FocusController?
    private static let keywords = ["tomato", "tomato 2", "pomodoro", "focus", "timer", "work", "concentrate"]
    private nonisolated static let quickStartRegex = try? NSRegularExpression(pattern: #"^(?:start\s+)?(focus|tomato|pomodoro|work|break|short\s+break|long\s+break)\s+(?:for\s+)?(\d{1,3})\s*(?:m|mins?|minutes?)?$"#)
    private nonisolated static let goalRegex = try? NSRegularExpression(pattern: #"^(?:focus\s+|tomato\s+)?goal[:\s]\s*(.+)$"#, options: .caseInsensitive)

    public convenience init(context: ModuleContext) {
        let live = context.preferences.isStandard
        let blocker = live ? WebsiteBlocker() : WebsiteBlocker(change: { _, _ in nil })
        let storage = FocusStorage(supportDirectory: context.supportDirectory, blocker: blocker)
        self.init(context: context, model: FocusModel(defaults: context.preferences, storage: storage, migratesLegacySettings: live))
    }

    init(context: ModuleContext, model: FocusModel) { self.context = context; self.model = model }
    public func start() { if controller == nil { controller = FocusController(model: model, host: context.host, moduleID: id) } }
    public func stop() {
        guard let controller else { return }
        controller.teardown()
        self.controller = nil
        Task { [weak self] in
            if let message = await self?.finishBlockingChanges(), let self, self.controller == nil {
                context.host.showHUD(message, symbol: "exclamationmark.triangle")
            }
        }
    }
    public func finishBlockingChanges() async -> String? { await model.storage?.blocker.finish() }
    public func menuItems() -> [NSMenuItem] { controller.map { [submenu(delegate: $0)] } ?? [] }
    public func settingsView() -> AnyView? { AnyView(FocusSettingsView(model: model)) }

    public func commands() -> [ModuleCommand] {
        let m = model; m.now = Date(); let kw = Self.keywords; var list: [ModuleCommand] = []
        if let phase = m.phase {
            var extras: [ModuleAction] = m.controlsEnabled ? [
                ModuleAction(m.isPaused ? "Resume" : "Pause", symbol: m.isPaused ? "play.fill" : "pause.fill") { [weak self] in self?.togglePause() },
                ModuleAction("Add 5 Minutes", symbol: "plus.circle") { [weak self] in self?.model.snoozeFive(); return "Added 5 minutes" },
                ModuleAction("Stop", symbol: "stop.fill") { [weak self] in self?.stopTimer() },
            ] : []
            extras.append(ModuleAction("Weekly Focus Stats", symbol: "chart.bar.xaxis") { [weak self] in self?.controller?.showStats(); return nil })
            list.append(ModuleCommand(id: "status", title: "Focus Timer", subtitle: m.goal.isEmpty ? m.headerTitle : m.goal,
                                      icon: .symbol(phase.isBreak ? "cup.and.saucer.fill" : "timer", color),
                                      keywords: kw + ["remaining", "time left", "status"],
                                      action: .run { [weak self] in self?.controller?.showTimer(); return nil })
                .accessory(m.headerTitle).extraActions(extras).metric(value: m.bigTime, caption: phase.title + (m.isPaused ? " · Paused" : m.isOvertime ? " · Over" : "")))
        }
        if m.controlsEnabled {
            if m.phase != .tomato { list.append(command("start", "Start Focus Session", subtitle: "\(m.tomatoMinutes) minutes", symbol: "timer", keywords: kw + ["start", "begin"]) { [weak self] in self?.startSession(.tomato, minutes: nil) }) }
            if m.phase?.isBreak != true {
                list += [
                    command("break", "Start Break", subtitle: "\(m.shortBreakMinutes) minutes", symbol: "cup.and.saucer.fill", keywords: kw + ["rest", "pause", "short break"]) { [weak self] in self?.startSession(.shortBreak, minutes: nil) },
                    command("long-break", "Start Long Break", subtitle: "\(m.longBreakMinutes) minutes", symbol: "sofa.fill", keywords: kw + ["rest", "long"]) { [weak self] in self?.startSession(.longBreak, minutes: nil) },
                ]
            }
            if m.phase != nil {
                list += [
                    command("pause", m.isPaused ? "Resume Focus Timer" : "Pause Focus Timer", subtitle: m.headerTitle, symbol: m.isPaused ? "play.fill" : "pause.fill", keywords: kw + ["pause", "resume", "continue", "hold"]) { [weak self] in self?.togglePause() },
                    command("stop", "Stop Focus Timer", subtitle: m.headerTitle, symbol: "stop.fill", keywords: kw + ["stop", "end", "cancel", "finish"]) { [weak self] in self?.stopTimer() },
                    command("snooze", "Add 5 Minutes to Focus Timer", symbol: "plus.circle.fill", keywords: kw + ["extend", "snooze", "more", "longer"]) { [weak self] in self?.model.snoozeFive(); return "Added 5 minutes" },
                ]
            }
        }
        return list + [
            command("show", "Show Focus Timer", subtitle: m.headerTitle, symbol: "timer", keywords: kw + ["window", "clock", "open"]) { [weak self] in self?.controller?.showTimer(); return nil },
            command("stats", "Weekly Focus Stats", subtitle: weekSummary(), symbol: "chart.bar.xaxis", keywords: kw + ["stats", "statistics", "history", "week", "report"]) { [weak self] in self?.controller?.showStats(); return nil },
            command("blocking", m.blockingEnabled ? "Turn Off Focus Blocking" : "Turn On Focus Blocking",
                    subtitle: "\(m.blockedSites.count) website\(m.blockedSites.count == 1 ? "" : "s"), \(m.blockedApps.count) app\(m.blockedApps.count == 1 ? "" : "s")",
                    symbol: "hand.raised.fill", keywords: kw + ["block", "blocking", "websites", "distractions", "sites"]) { [weak self] in
                guard let self else { return nil }; self.model.blockingEnabled.toggle(); return self.model.blockingEnabled ? "Focus blocking on" : "Focus blocking off"
            },
            command("settings", "Focus Timer Settings", symbol: "gearshape.fill", keywords: kw + ["preferences", "options", "durations"]) { [weak self] in if let self { self.context.host.openSettings(self.id) }; return nil },
        ]
    }

    public func results(for query: String) -> [ModuleCommand] {
        if let goal = Self.parseGoal(query) { return [command("set-goal", "Set Focus Goal", subtitle: goal, symbol: "target") { [weak self] in self?.model.goal = goal; return "Goal set" }] }
        guard model.controlsEnabled, let (activity, minutes) = Self.parseQuickStart(query) else { return [] }
        let time = Date().addingTimeInterval(TimeInterval(minutes * 60)).formatted(date: .omitted, time: .shortened)
        return [command("quick", "Start \(minutes)-Minute \(activity == .tomato ? "Focus Session" : activity.title)", subtitle: "Ends at \(time)",
                        symbol: activity == .tomato ? "timer" : "cup.and.saucer.fill") { [weak self] in self?.startSession(activity, minutes: minutes) }]
    }

    nonisolated static func parseQuickStart(_ query: String) -> (Activity, Int)? {
        let t = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let r = quickStartRegex, let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let wr = Range(m.range(at: 1), in: t), let nr = Range(m.range(at: 2), in: t), let mins = Int(t[nr]) else { return nil }
        let w = t[wr], act: Activity = w.hasPrefix("long") ? .longBreak : w.hasSuffix("break") ? .shortBreak : .tomato
        return (1...(act == .tomato ? 180 : 120)).contains(mins) ? (act, mins) : nil
    }

    nonisolated static func parseGoal(_ query: String) -> String? {
        let t = query.trimmingCharacters(in: .whitespaces)
        guard let r = goalRegex, let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let gr = Range(m.range(at: 1), in: t) else { return nil }
        let g = t[gr].trimmingCharacters(in: .whitespaces); return g.isEmpty ? nil : g
    }

    private func startSession(_ activity: Activity, minutes: Int?) -> String? {
        guard model.controlsEnabled else { return "Sessions follow the clock in Sync to hour mode" }
        let len = minutes ?? model.minutes(for: activity)
        model.start(activity, minutes: len)
        guard model.phase != nil else { return "\(activity.title) skipped" }
        switch activity { case .tomato: return "Focusing for \(len) min"; case .shortBreak: return "Break for \(len) min"; case .longBreak: return "Long break for \(len) min" }
    }

    private func togglePause() -> String? { model.togglePause(); return model.isPaused ? "Focus Timer paused" : "Focus Timer resumed" }
    private func stopTimer() -> String? { let was = model.phase; model.stop(); return was?.isBreak == true ? "Break stopped" : "Focus session stopped" }
    private func weekSummary() -> String {
        let done = model.sessions.filter { $0.kind == .tomato && $0.start >= WeekMath.monday(of: Date()) }
        return "\(done.count) focus session\(done.count == 1 ? "" : "s") this week · \(XCastFormat.durationMinutes(done.reduce(0) { $0 + $1.minutes }))"
    }

    public func livePills() -> [ModuleLivePill] {
        guard let phase = model.phase else { return [] }
        model.now = Date()
        var quick: (@MainActor () -> String?)?
        if model.controlsEnabled { quick = { [weak self] in self?.model.togglePause(); return nil } }
        return [ModuleLivePill(
            id: "focus-active", moduleID: id, title: model.bigTime, subtitle: phase.title + (model.isPaused ? " · Paused" : ""),
            symbol: phase.isBreak ? "cup.and.saucer.fill" : "timer", tint: phase.isBreak ? XCastAccent.breakTint : XCastAccent.focus, priority: 80,
            openAction: { [weak self] in if let self { self.context.host.openWorkspace(self.id) } },
            quickAction: quick, quickActionSymbol: model.isPaused ? "play.fill" : "pause.fill", quickActionHelp: model.isPaused ? "Resume Focus Timer" : "Pause Focus Timer")]
    }

    public func workspace() -> ModuleWorkspace? {
        let model = self.model
        return ModuleWorkspace(id: id, title: "Focus Timer", symbol: symbol, tint: XCastAccent.focus,
                               subtitle: "Pomodoro sessions, goals, blocking and weekly stats",
                               onAppear: { model.now = Date() }, makeView: { AnyView(FocusWorkspaceView(model: model)) })
    }
}
