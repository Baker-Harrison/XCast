import Foundation
import XCastKit

enum GreenButtonAppearance: String, CaseIterable, Codable { case standard = "Standard", compact = "Compact", horizontal = "Horizontal" }
enum GreenButtonModifier: String, CaseIterable, Codable { case control = "Control", command = "Command" }
enum AreaAppearance: String, CaseIterable, Codable { case automatic = "Automatic", custom = "Custom" }
enum TargetAppearance: String, CaseIterable, Codable { case automatic = "Automatic", light = "Light", dark = "Dark", inverse = "Inverse", custom = "Custom" }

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
        func cmds(_ k: String, _ fb: [Command]) -> [Command] { (value(k) as? Data).flatMap { try? JSONDecoder().decode([Command].self, from: $0) } ?? fb }
        func pick<T: RawRepresentable>(_ k: String, _ fb: T) -> T where T.RawValue == String { (value(k) as? String).flatMap(T.init(rawValue:)) ?? fb }
        horizontalCommands = cmds("horizontalCommands", horizontalCommands)
        verticalCommands = cmds("verticalCommands", verticalCommands)
        snapWindows = value("snapWindows") as? Bool ?? snapWindows
        restoreToOriginalSize = value("restoreToOriginalSize") as? Bool ?? restoreToOriginalSize
        showGreenButtonMenu = value("showGreenButtonMenu") as? Bool ?? showGreenButtonMenu
        greenButtonDelay = (value("greenButtonDelay") as? NSNumber)?.doubleValue ?? greenButtonDelay
        greenButtonAppearance = pick("greenButtonAppearance", greenButtonAppearance)
        greenButtonModifier = pick("greenButtonModifier", greenButtonModifier)
        paddingEnabled = value("paddingEnabled") as? Bool ?? paddingEnabled
        padding = (value("padding") as? NSNumber)?.doubleValue ?? padding
        fitTightlyToScreenEdges = value("fitTightlyToScreenEdges") as? Bool ?? fitTightlyToScreenEdges
        highlightActivationAreas = value("highlightActivationAreas") as? Bool ?? highlightActivationAreas
        activationAreaAppearance = pick("activationAreaAppearance", activationAreaAppearance)
        activationAreaScale = (value("activationAreaScale") as? NSNumber)?.doubleValue ?? activationAreaScale
        activationAreaEdgeWidth = (value("activationAreaEdgeWidth") as? NSNumber)?.doubleValue ?? activationAreaEdgeWidth
        activationAreaOutline = (value("activationAreaOutline") as? NSNumber)?.doubleValue ?? activationAreaOutline
        targetAreaAppearance = pick("targetAreaAppearance", targetAreaAppearance)
        targetAreaOutline = (value("targetAreaOutline") as? NSNumber)?.doubleValue ?? targetAreaOutline
        ignoredApps = value("ignoredApps") as? [String] ?? ignoredApps
        syncsWithICloud = value("preferencesSync") as? Bool ?? syncsWithICloud
    }

    static func perKeyMigration(legacy: @escaping () -> PreferenceStore?) -> SettingsMigration<WindowsSettings> {
        SettingsMigration { preferences, _ in
            let hasNew = perKeyNames.contains { preferences.contains(perKeyPrefix + $0) }
            if !hasNew, let old = legacy(), perKeyNames.contains(where: { old.contains($0) }) {
                return WindowsSettings { old.object(forKey: $0) }
            }
            return hasNew ? WindowsSettings { preferences.object(forKey: perKeyPrefix + $0) } : nil
        }
    }

    var allCommands: [Command] { horizontalCommands + verticalCommands }
    func commands(_ axis: Axis) -> [Command] { axis == .horizontal ? horizontalCommands : verticalCommands }
    func command(_ stableID: String, axis: Axis) -> Command? { commands(axis).first { $0.kind != .divider && $0.stableID == stableID } }
    func command(for shortcut: Shortcut, axis: Axis) -> Command? { commands(axis).first { $0.shortcutEnabled && $0.shortcut == shortcut } }
    func isIgnored(_ bundleID: String?) -> Bool { bundleID.map(ignoredApps.contains) ?? false }

    var launcherCommands: [Command] {
        var seen = Set<String>()
        return allCommands.filter { $0.kind != .divider && !$0.isHiddenFeature && seen.insert($0.stableID).inserted }
    }

    var hotKeyShortcuts: [Shortcut] {
        var seen: [Shortcut] = []
        for c in allCommands where c.kind != .divider && !c.isHiddenFeature && c.shortcutEnabled {
            if let s = c.shortcut, !seen.contains(s) { seen.append(s) }
        }
        return seen
    }

    mutating func update(_ stableID: String, _ change: (inout Command) -> Void) {
        for i in horizontalCommands.indices where horizontalCommands[i].kind != .divider && horizontalCommands[i].stableID == stableID { change(&horizontalCommands[i]) }
        for i in verticalCommands.indices where verticalCommands[i].kind != .divider && verticalCommands[i].stableID == stableID { change(&verticalCommands[i]) }
    }

    mutating func toggleIgnored(_ bundleID: String) {
        if let i = ignoredApps.firstIndex(of: bundleID) { ignoredApps.remove(at: i) } else { ignoredApps.append(bundleID) }
    }

    mutating func resetCommands() {
        let d = WindowsSettings(); horizontalCommands = d.horizontalCommands; verticalCommands = d.verticalCommands
    }

    mutating func resetPreferences() {
        var fresh = WindowsSettings()
        (fresh.horizontalCommands, fresh.verticalCommands, fresh.ignoredApps, fresh.syncsWithICloud) = (horizontalCommands, verticalCommands, ignoredApps, syncsWithICloud)
        self = fresh
    }

    func syncedCopy(keepingLocal local: WindowsSettings) -> WindowsSettings {
        var copy = self; copy.syncsWithICloud = local.syncsWithICloud; return copy
    }
}
