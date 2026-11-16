import AppKit
import XCastKit
import Combine
import Foundation

@MainActor
extension FocusModel {
    func loadSettings() -> Bool {
        var migrated = false
        var data = defaults.data(forKey: Self.settingsKey)
        if data == nil, defaults.isStandard,
           let legacy = PreferenceStore.suite(named: Self.legacyDomain)?.data(forKey: Self.legacySettingsKey) {
            data = legacy
            migrated = true
        }
        guard let data, let blob = try? JSONDecoder().decode(SettingsBlob.self, from: data) else { return false }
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
        return migrated
    }

    func saveSettings() {
        guard ready else { return }
        let blob = SettingsBlob(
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
        if let data = try? JSONEncoder().encode(blob) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }

    func rememberFloater(origin: CGPoint) {
        floaterX = origin.x
        floaterY = origin.y
        saveSettings()
    }

    func loadSessions() {
        guard let sessionsURL, let data = try? Data(contentsOf: sessionsURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        sessions = (try? decoder.decode([Session].self, from: data)) ?? []
    }

    static let sessionsIO = DispatchQueue(label: "xcast.focus.sessions", qos: .utility)

    func saveSessions() {
        guard let sessionsURL else { return }
        let snapshot = sessions
        Self.sessionsIO.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: sessionsURL, options: .atomic)
            }
        }
    }

    func flushWrites() { Self.sessionsIO.sync {} }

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
        if let data = try? JSONEncoder().encode(blob) {
            defaults.set(data, forKey: Self.runningKey)
        }
    }

    func clearRunning() {
        defaults.removeObject(forKey: Self.runningKey)
    }

    func restoreRunning() {
        guard endMode != .syncHour,
              let data = defaults.data(forKey: Self.runningKey),
              let blob = try? JSONDecoder().decode(RunningBlob.self, from: data) else { return }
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
