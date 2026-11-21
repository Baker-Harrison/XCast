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

struct FocusSettings: Codable, Equatable {
    var tomatoMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15
    var tomatoesUntilLong = 4
    var endMode = EndMode.ask
    var showMenuClock = true
    var hideSeconds = false
    var alwaysShowBreakTimer = true
    var pinOnTop = false
    var playSound = true
    var blockingEnabled = false
    var blockedSites: [String] = []
    var blockedApps: [BlockedApp] = []
    var hotkey = HotkeyPreset.controlCommandT
    var appearance: AppearanceMode? = .system
    var goal = ""
    var completedTomatoesInCycle = 0
    var nextIsBreak = false
    var floaterOriginX: Double?
    var floaterOriginY: Double?
    var showStatusItem: Bool? = true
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
