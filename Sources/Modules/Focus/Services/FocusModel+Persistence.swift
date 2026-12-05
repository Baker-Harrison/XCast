import CoreGraphics
import Foundation
import XCastCore
import XCastKit

@MainActor
extension FocusModel {
    func normalizeSettings() {
        var value = settingsStore.value
        value.tomatoMinutes = min(180, max(1, value.tomatoMinutes))
        value.shortBreakMinutes = min(120, max(0, value.shortBreakMinutes))
        value.longBreakMinutes = min(120, max(1, value.longBreakMinutes))
        value.tomatoesUntilLong = min(12, max(0, value.tomatoesUntilLong))
        if value.hotkey == .controlOptionT { value.hotkey = .controlCommandT }
        if value.appearance == nil { value.appearance = .system }
        if value.showStatusItem == nil { value.showStatusItem = true }
        if value != settingsStore.value { settingsStore.value = value }
    }

    func rememberFloater(origin: CGPoint) {
        settingsStore.update {
            $0.floaterOriginX = origin.x
            $0.floaterOriginY = origin.y
        }
    }

    func loadSessions() {
        guard let storage else { return }
        sessions = storage.loadSessions()
    }

    func saveSessions() { storage?.saveSessions(sessions) }
    func flushWrites() { storage?.flush() }

    func saveRunning() {
        guard ready, endMode != .syncHour else { return }
        guard let phase else { clearRunning(); return }
        defaults.encode(
            RunningBlob(
                phase: phase,
                endDate: endDate,
                planned: planned,
                startedAt: startedAt,
                pausedRemaining: pausedRemaining,
                counted: counted,
                announced: announced,
                goal: goal
            ),
            forKey: Self.runningKey
        )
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
