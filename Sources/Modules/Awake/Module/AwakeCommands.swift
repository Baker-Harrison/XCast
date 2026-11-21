import AppKit
import XCastKit

extension AwakeModule {
    private static let keywords = ["awake", "caffeinate", "amphetamine", "sleep", "insomnia", "coffee"]

    public func commands() -> [ModuleCommand] {
        let keywords = Self.keywords
        var list: [ModuleCommand] = []
        if let current = sessions.session {
            var subtitle = current.kind.title
            if let remaining = current.remaining { subtitle += " · \(AwakeFormat.duration(remaining)) left" }
            list.append(command("toggle", "End Keep Awake Session", subtitle: subtitle, symbol: "bolt.slash.fill",
                                keywords: keywords + ["stop", "end"]) { [weak self] in
                self?.endSessionByUser()
                return "Your Mac can sleep again"
            }.accessory("Active"))
            if current.endDate != nil {
                list.append(ModuleCommand(id: "extend", title: "Extend Keep Awake Session", subtitle: subtitle,
                                          icon: .symbol("plus.circle.fill", color), keywords: keywords + ["more", "longer"],
                                          action: .list(title: "Extend Session", placeholder: "Extend by…") { [weak self] in
                                              self?.extensionCommands() ?? []
                                          }))
            }
        } else {
            list.append(command("toggle", "Keep Mac Awake", subtitle: settings.value.defaultSessionKind.title, symbol: "bolt.fill",
                                keywords: keywords + ["start"]) { [weak self] in
                self?.sessions.startDefault()
                return "Keeping your Mac awake"
            })
        }
        list.append(ModuleCommand(id: "for", title: "Keep Mac Awake For…", subtitle: "Pick a duration or a time",
                                  icon: .symbol("timer", color), keywords: keywords + ["duration", "until", "timer"],
                                  action: .list(title: "Keep Awake For", placeholder: "Search durations…") { [weak self] in
                                      self?.durationCommands() ?? []
                                  }))
        list.append(ModuleCommand(id: "while-app", title: "Keep Mac Awake While App Is Running",
                                  icon: .symbol("app.badge.checkmark", color), keywords: keywords,
                                  action: .list(title: "While App Is Running", placeholder: "Search running apps…") { [weak self] in
                                      self?.runningAppCommands() ?? []
                                  }))
        list.append(command("while-download", "Keep Mac Awake Until Download Finishes", symbol: "arrow.down.circle.fill",
                            keywords: keywords + ["download", "file"]) { [weak self] in
            self?.startFromPrompt(AwakeSessionPrompts.whileDownloading)
            return nil
        })
        list.append(command("sleep-display", "Sleep Display Now", subtitle: "Keep Awake", symbol: "display",
                            keywords: ["screen", "monitor", "off"]) {
            DisplayControl.sleepDisplayNow()
            return nil
        })
        let prefs = settings.value
        list.append(command("triggers", prefs.triggersEnabled ? "Turn Off Keep Awake Triggers" : "Turn On Keep Awake Triggers",
                            subtitle: "\(prefs.triggers.count) trigger\(prefs.triggers.count == 1 ? "" : "s")",
                            symbol: "bolt.badge.automatic.fill", keywords: keywords + ["automatic", "trigger"]) { [weak self] in
            guard let self else { return nil }
            self.settings.update { $0.triggersEnabled.toggle() }
            return self.settings.value.triggersEnabled ? "Triggers on" : "Triggers off"
        })
        list.append(command("settings", "Keep Awake Settings", symbol: "gearshape.fill",
                            keywords: keywords + ["preferences", "options"]) { [weak self] in
            guard let self else { return nil }
            self.context.host.openSettings(self.id)
            return nil
        })
        return list
    }

    public func results(for query: String) -> [ModuleCommand] {
        guard let seconds = AwakeDurationQuery.seconds(in: query) else { return [] }
        let label = AwakeFormat.duration(seconds)
        return [command("quick", "Keep Mac Awake for \(label)",
                        subtitle: "Ends at \(AwakeFormat.dateTime(Date().addingTimeInterval(seconds)))", symbol: "bolt.fill") { [weak self] in
            self?.sessions.start(.duration(seconds))
            return "Keeping your Mac awake for \(label)"
        }]
    }

    func extensionCommands() -> [ModuleCommand] {
        [15, 30, 60, 120].map { minutes in
            let seconds = Double(minutes) * 60
            return command("extend-\(minutes)", "Extend by \(AwakeFormat.duration(seconds))", symbol: "plus.circle") { [weak self] in
                self?.sessions.extend(by: seconds)
                return "Extended by \(AwakeFormat.duration(seconds))"
            }
        }
    }

    func durationCommands() -> [ModuleCommand] {
        var list = [command("indefinitely", "Indefinitely", symbol: "infinity") { [weak self] in
            self?.sessions.start(.indefinite)
            return "Keeping your Mac awake"
        }]
        for minutes in [15, 30, 45, 60, 120, 180, 240, 480, 720] {
            let seconds = Double(minutes) * 60
            list.append(command("for-\(minutes)", AwakeFormat.duration(seconds),
                                subtitle: "Until \(AwakeFormat.dateTime(Date().addingTimeInterval(seconds)))", symbol: "clock") { [weak self] in
                self?.sessions.start(.duration(seconds))
                return "Keeping your Mac awake for \(AwakeFormat.duration(seconds))"
            })
        }
        list.append(command("custom", "Custom Duration…", symbol: "slider.horizontal.3") { [weak self] in
            self?.startFromPrompt(AwakeSessionPrompts.customDuration)
            return nil
        })
        list.append(command("until", "Until a Specific Time…", symbol: "calendar.badge.clock") { [weak self] in
            self?.startFromPrompt(AwakeSessionPrompts.untilTime)
            return nil
        })
        return list
    }

    private func runningAppCommands() -> [ModuleCommand] {
        SystemProbe.userApps().compactMap { app in
            guard let bundleID = app.bundleIdentifier else { return nil }
            let name = app.localizedName ?? bundleID
            return ModuleCommand(id: "app-\(bundleID)", title: name, subtitle: "Keep awake while it runs",
                                 icon: .fileIcon(app.bundleURL?.path, fallback: "app", color),
                                 action: .run { [weak self] in
                                     self?.sessions.start(.whileApp(bundleID: bundleID, name: name))
                                     return "Keeping your Mac awake while \(name) runs"
                                 })
        }
    }

    private func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String, keywords: [String] = [],
                         run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }
}
