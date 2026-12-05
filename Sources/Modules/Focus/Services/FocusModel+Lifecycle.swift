import AppKit
import XCastKit
import Combine
import Foundation

@MainActor
extension FocusModel {
    func handleElapsed() {
        guard let phase else { return }
        switch endMode {
        case .syncHour:
            return
        case .autostart:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            chime(for: phase)
            let finished = phase
            closeOpenSession(completed: true)
            onAttention?()
            let next: Activity
            if finished == .tomato {
                let long = self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong
                next = long ? .longBreak : .shortBreak
            } else {
                next = .tomato
            }
            begin(next, minutes: minutes(for: next))
        case .silent:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            if phase.isBreak { chime(for: phase) }
            saveRunning()
        case .ask:
            guard !announced else { return }
            announced = true
            noteCompletion(of: phase)
            chime(for: phase)
            saveRunning()
            let prompt = makePrompt(for: phase)
            pendingPrompt = prompt
            onAttention?()
            onPrompt?(prompt)
        }
    }

    func makePrompt(for activity: Activity) -> Prompt {
        if activity == .tomato {
            let long = self.tomatoesUntilLong > 0 && self.completedTomatoesInCycle >= self.tomatoesUntilLong
            return Prompt(
                title: "Focus session is over",
                detail: "You can add 5 more minutes, or take a break.",
                primary: long ? "Start Long Break" : "Start Break"
            )
        }
        let name = activity == .longBreak ? "Long break is over" : "Break is over"
        return Prompt(
            title: name,
            detail: "You can add 5 more minutes, or start the next focus session.",
            primary: "Start Focus"
        )
    }

    func noteCompletion(of activity: Activity) {
        guard !counted else { return }
        counted = true
        if activity == .tomato {
            self.completedTomatoesInCycle += 1
            self.nextIsBreak = true
        } else if activity == .longBreak {
            self.completedTomatoesInCycle = 0
            self.nextIsBreak = false
        } else {
            self.nextIsBreak = false
        }
    }

    func closeOpenSession(completed: Bool) {
        guard let phase, let startedAt else { return }
        let end = Date()
        guard end.timeIntervalSince(startedAt) >= 1 else { return }
        sessions.append(Session(id: UUID(), kind: phase, start: startedAt, end: end, goal: goal, completed: completed))
        sessions.sort { $0.start < $1.start }
        saveSessions()
    }

    func updateSync(logBoundary: Bool) {
        let slice = SyncSchedule.slice(at: now, workMinutes: self.tomatoMinutes, breakMinutes: self.shortBreakMinutes)
        if syncKind != slice.kind {
            if logBoundary, syncKind?.isBreak == true { chime(for: .shortBreak) }
            if logBoundary, let previous = syncKind, let syncStarted {
                let end = now
                if end.timeIntervalSince(syncStarted) >= 1 {
                    sessions.append(Session(id: UUID(), kind: previous, start: syncStarted, end: end, goal: goal, completed: true))
                    sessions.sort { $0.start < $1.start }
                    saveSessions()
                }
            }
            syncKind = slice.kind
            syncStarted = now
            refreshBlocking()
        }
        let plannedLength = max(1, slice.end.timeIntervalSince(slice.start))
        if phase != slice.kind { phase = slice.kind }
        if endDate != slice.end { endDate = slice.end }
        if planned != plannedLength { planned = plannedLength }
        if pausedRemaining != nil { pausedRemaining = nil }
        if startedAt != syncStarted { startedAt = syncStarted }
    }
}
