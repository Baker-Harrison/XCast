import AppKit
import XCastCore
import XCastKit
import Combine
import Foundation

@MainActor
extension FocusModel {
    func loadSettings() {
        let blob = settingsStore.value
        tomatoMinutes = min(180, max(1, blob.tomatoMinutes))
        shortBreakMinutes = min(120, max(0, blob.shortBreakMinutes))
        longBreakMinutes = min(120, max(1, blob.longBreakMinutes))
        tomatoesUntilLong = min(12, max(0, blob.tomatoesUntilLong))
        endMode = blob.endMode
        showMenuClock = blob.showMenuClock
        hideSeconds = blob.hideSeconds
        alwaysShowBreakTimer = blob.alwaysShowBreakTimer
        pinOnTop = blob.pinOnTop
        playSound = blob.playSound
        blockingEnabled = blob.blockingEnabled
        blockedSites = blob.blockedSites
        blockedApps = blob.blockedApps
        hotkey = blob.hotkey == .controlOptionT ? .controlCommandT : blob.hotkey
        appearance = blob.appearance ?? .system
        goal = blob.goal
        completedTomatoesInCycle = blob.completedTomatoesInCycle
        nextIsBreak = blob.nextIsBreak
        floaterX = blob.floaterOriginX
        floaterY = blob.floaterOriginY
        showStatusItem = blob.showStatusItem ?? true
    }

    func saveSettings() {
        guard ready else { return }
        settingsStore.value = FocusSettings(
            tomatoMinutes: tomatoMinutes,
            shortBreakMinutes: shortBreakMinutes,
            longBreakMinutes: longBreakMinutes,
            tomatoesUntilLong: tomatoesUntilLong,
            endMode: endMode,
            showMenuClock: showMenuClock,
            hideSeconds: hideSeconds,
            alwaysShowBreakTimer: alwaysShowBreakTimer,
            pinOnTop: pinOnTop,
            playSound: playSound,
            blockingEnabled: blockingEnabled,
            blockedSites: blockedSites,
            blockedApps: blockedApps,
            hotkey: hotkey,
            appearance: appearance,
            goal: goal,
            completedTomatoesInCycle: completedTomatoesInCycle,
            nextIsBreak: nextIsBreak,
            floaterOriginX: floaterX,
            floaterOriginY: floaterY,
            showStatusItem: showStatusItem
        )
    }

    func rememberFloater(origin: CGPoint) {
        floaterX = origin.x
        floaterY = origin.y
        saveSettings()
    }

    func loadSessions() {
        guard let storage else { return }
        sessions = storage.loadSessions()
    }

    func saveSessions() {
        storage?.saveSessions(sessions)
    }

    func flushWrites() { storage?.flush() }

    func saveRunning() {
        guard ready, endMode != .syncHour else { return }
        guard let phase else { clearRunning(); return }
        let blob = RunningBlob(
            phase: phase,
            endDate: endDate,
            planned: planned,
            startedAt: startedAt,
            pausedRemaining: pausedRemaining,
            counted: counted,
            announced: announced,
            goal: goal
        )
        defaults.encode(blob, forKey: Self.runningKey)
    }

    func clearRunning() {
        defaults.removeObject(forKey: Self.runningKey)
    }

    func restoreRunning() {
        guard endMode != .syncHour,
            let blob = defaults.decode(RunningBlob.self, forKey: Self.runningKey) else { return }
        phase = blob.phase
        endDate = blob.endDate
        planned = blob.planned
        startedAt = blob.startedAt
        pausedRemaining = blob.pausedRemaining
        counted = blob.counted
        announced = blob.announced
        if !blob.goal.isEmpty { goal = blob.goal }
    }
}
