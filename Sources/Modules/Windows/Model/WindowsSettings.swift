import Foundation
import XCastKit

enum GreenButtonAppearance: String, CaseIterable, Codable { case standard = "Standard", compact = "Compact", horizontal = "Horizontal" }
enum GreenButtonModifier: String, CaseIterable, Codable { case control = "Control", command = "Command" }
enum AreaAppearance: String, CaseIterable, Codable { case automatic = "Automatic", custom = "Custom" }
enum TargetAppearance: String, CaseIterable, Codable {
    case automatic = "Automatic", light = "Light", dark = "Dark", inverse = "Inverse", custom = "Custom"
}

struct WindowsSettings: Codable, Equatable {
    var horizontalCommands = DefaultCommands.horizontal.map(Command.init(def:))
    var verticalCommands = DefaultCommands.vertical.map(Command.init(def:))
    var snapWindows = true
    var restoreToOriginalSize = true
    var showGreenButtonMenu = true
    var greenButtonDelay = 0.5
    var greenButtonAppearance = GreenButtonAppearance.standard
    var greenButtonModifier = GreenButtonModifier.control
    var paddingEnabled = false
    var padding = 8.0
    var fitTightlyToScreenEdges = false
    var highlightActivationAreas = false
    var activationAreaAppearance = AreaAppearance.automatic
    var activationAreaScale = 0.8
    var activationAreaEdgeWidth = 8.0
    var activationAreaOutline = 1.0
    var targetAreaAppearance = TargetAppearance.automatic
    var targetAreaOutline = 2.0
    var ignoredApps: [String] = []
    var syncsWithICloud = false

    static let key = "windows.settings.v1"
    static let perKeyPrefix = "windows."
    static let legacyDomain = "dev.local.magnetclone"

    static let perKeyNames = [
        "horizontalCommands", "verticalCommands", "snapWindows", "restoreToOriginalSize",
        "showGreenButtonMenu", "greenButtonDelay", "greenButtonAppearance", "greenButtonModifier",
        "paddingEnabled", "padding", "fitTightlyToScreenEdges", "highlightActivationAreas",
        "activationAreaAppearance", "activationAreaScale", "activationAreaEdgeWidth", "activationAreaOutline",
        "targetAreaAppearance", "targetAreaOutline", "ignoredApps", "preferencesSync",
    ]

    init() {}

    init(perKeyValue value: (String) -> Any?) {
        let defaults = WindowsSettings()
        func commands(_ name: String, _ fallback: [Command]) -> [Command] {
            (value(name) as? Data).flatMap { try? JSONDecoder().decode([Command].self, from: $0) } ?? fallback
        }
        func flag(_ name: String, _ fallback: Bool) -> Bool { value(name) as? Bool ?? fallback }
        func number(_ name: String, _ fallback: Double) -> Double { (value(name) as? NSNumber)?.doubleValue ?? fallback }
        func choice<T: RawRepresentable>(_ name: String, _ fallback: T) -> T where T.RawValue == String {
            (value(name) as? String).flatMap(T.init(rawValue:)) ?? fallback
        }
        horizontalCommands = commands("horizontalCommands", defaults.horizontalCommands)
        verticalCommands = commands("verticalCommands", defaults.verticalCommands)
        snapWindows = flag("snapWindows", defaults.snapWindows)
        restoreToOriginalSize = flag("restoreToOriginalSize", defaults.restoreToOriginalSize)
        showGreenButtonMenu = flag("showGreenButtonMenu", defaults.showGreenButtonMenu)
        greenButtonDelay = number("greenButtonDelay", defaults.greenButtonDelay)
        greenButtonAppearance = choice("greenButtonAppearance", defaults.greenButtonAppearance)
        greenButtonModifier = choice("greenButtonModifier", defaults.greenButtonModifier)
        paddingEnabled = flag("paddingEnabled", defaults.paddingEnabled)
        padding = number("padding", defaults.padding)
        fitTightlyToScreenEdges = flag("fitTightlyToScreenEdges", defaults.fitTightlyToScreenEdges)
        highlightActivationAreas = flag("highlightActivationAreas", defaults.highlightActivationAreas)
        activationAreaAppearance = choice("activationAreaAppearance", defaults.activationAreaAppearance)
        activationAreaScale = number("activationAreaScale", defaults.activationAreaScale)
        activationAreaEdgeWidth = number("activationAreaEdgeWidth", defaults.activationAreaEdgeWidth)
        activationAreaOutline = number("activationAreaOutline", defaults.activationAreaOutline)
        targetAreaAppearance = choice("targetAreaAppearance", defaults.targetAreaAppearance)
        targetAreaOutline = number("targetAreaOutline", defaults.targetAreaOutline)
        ignoredApps = value("ignoredApps") as? [String] ?? defaults.ignoredApps
        syncsWithICloud = flag("preferencesSync", defaults.syncsWithICloud)
    }

    static func perKeyMigration(legacy: @escaping () -> PreferenceStore?) -> SettingsMigration<WindowsSettings> {
        SettingsMigration { preferences, _ in
            if let old = legacy(), perKeyNames.contains(where: { old.contains($0) }),
               !perKeyNames.contains(where: { preferences.contains(perKeyPrefix + $0) }) {
                return WindowsSettings { old.object(forKey: $0) }
            }
            guard perKeyNames.contains(where: { preferences.contains(perKeyPrefix + $0) }) else { return nil }
            return WindowsSettings { preferences.object(forKey: perKeyPrefix + $0) }
        }
    }

    var allCommands: [Command] { horizontalCommands + verticalCommands }

    func commands(_ axis: Axis) -> [Command] { axis == .horizontal ? horizontalCommands : verticalCommands }

    func command(_ stableID: String, axis: Axis) -> Command? {
        commands(axis).first { $0.kind != .divider && $0.stableID == stableID }
    }

    var launcherCommands: [Command] {
        var seen = Set<String>()
        return allCommands.filter { $0.kind != .divider && !$0.isHiddenFeature && seen.insert($0.stableID).inserted }
    }

    var hotKeyShortcuts: [Shortcut] {
        var seen: [Shortcut] = []
        for command in allCommands where command.kind != .divider && !command.isHiddenFeature && command.shortcutEnabled {
            if let shortcut = command.shortcut, !seen.contains(shortcut) { seen.append(shortcut) }
        }
        return seen
    }

    func command(for shortcut: Shortcut, axis: Axis) -> Command? {
        commands(axis).first { $0.shortcutEnabled && $0.shortcut == shortcut }
    }

    mutating func update(_ stableID: String, _ change: (inout Command) -> Void) {
        for i in horizontalCommands.indices where horizontalCommands[i].kind != .divider && horizontalCommands[i].stableID == stableID {
            change(&horizontalCommands[i])
        }
        for i in verticalCommands.indices where verticalCommands[i].kind != .divider && verticalCommands[i].stableID == stableID {
            change(&verticalCommands[i])
        }
    }

    func isIgnored(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return ignoredApps.contains(bundleID)
    }

    mutating func toggleIgnored(_ bundleID: String) {
        if let i = ignoredApps.firstIndex(of: bundleID) { ignoredApps.remove(at: i) } else { ignoredApps.append(bundleID) }
    }

    mutating func resetCommands() {
        let defaults = WindowsSettings()
        horizontalCommands = defaults.horizontalCommands
        verticalCommands = defaults.verticalCommands
    }

    mutating func resetPreferences() {
        var fresh = WindowsSettings()
        fresh.horizontalCommands = horizontalCommands
        fresh.verticalCommands = verticalCommands
        fresh.ignoredApps = ignoredApps
        fresh.syncsWithICloud = syncsWithICloud
        self = fresh
    }

    func syncedCopy(keepingLocal local: WindowsSettings) -> WindowsSettings {
        var copy = self
        copy.syncsWithICloud = local.syncsWithICloud
        return copy
    }
}
