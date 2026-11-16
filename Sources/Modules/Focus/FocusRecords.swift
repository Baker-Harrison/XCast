import AppKit
import XCastKit
import Combine
import Foundation

struct Session: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: Activity
    var start: Date
    var end: Date
    var goal: String
    var completed: Bool

    var minutes: Int {
        max(1, Int((end.timeIntervalSince(start) / 60).rounded()))
    }
}

struct BlockedApp: Identifiable, Codable, Equatable {
    var id: String { bundleID }
    var bundleID: String
    var name: String
}

struct SyncSlice: Equatable {
    var kind: Activity
    var start: Date
    var end: Date
}

struct Prompt: Equatable {
    var title: String
    var detail: String
    var primary: String
}

struct SettingsBlob: Codable {
    var tomatoMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var tomatoesUntilLong: Int
    var endMode: EndMode
    var showMenuClock: Bool
    var hideSeconds: Bool
    var alwaysShowBreakTimer: Bool
    var pinOnTop: Bool
    var playSound: Bool
    var blockingEnabled: Bool
    var blockedSites: [String]
    var blockedApps: [BlockedApp]
    var hotkey: HotkeyPreset
    var appearance: AppearanceMode?
    var goal: String
    var completedTomatoesInCycle: Int
    var nextIsBreak: Bool
    var floaterOriginX: Double?
    var floaterOriginY: Double?
    var showStatusItem: Bool?
}

struct RunningBlob: Codable {
    var phase: Activity
    var endDate: Date?
    var planned: TimeInterval
    var startedAt: Date?
    var pausedRemaining: TimeInterval?
    var counted: Bool
    var announced: Bool
    var goal: String
}
