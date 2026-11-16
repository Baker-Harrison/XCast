import AppKit
import XCastKit
import Combine
import Foundation

enum SyncSchedule {
    static func slice(at date: Date, workMinutes: Int, breakMinutes: Int, calendar: Calendar = .current) -> SyncSlice {
        let work = max(1, workMinutes)
        let brk = max(0, breakMinutes)
        let hourStart = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let elapsed = date.timeIntervalSince(hourStart)
        var cursor = 0.0
        while cursor < 59.999 {
            let workEnd = min(60.0, cursor + Double(work))
            if elapsed < workEnd * 60 {
                return SyncSlice(
                    kind: .tomato,
                    start: hourStart.addingTimeInterval(cursor * 60),
                    end: hourStart.addingTimeInterval(workEnd * 60)
                )
            }
            let breakEnd = min(60.0, workEnd + Double(brk))
            if brk > 0, elapsed < breakEnd * 60, breakEnd > workEnd {
                return SyncSlice(
                    kind: .shortBreak,
                    start: hourStart.addingTimeInterval(workEnd * 60),
                    end: hourStart.addingTimeInterval(breakEnd * 60)
                )
            }
            let next = brk > 0 ? breakEnd : workEnd
            if next <= cursor + 0.001 { break }
            cursor = next
        }
        return SyncSlice(kind: .tomato, start: hourStart, end: hourStart.addingTimeInterval(3600))
    }
}
