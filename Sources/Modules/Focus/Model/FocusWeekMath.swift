import Foundation

enum WeekMath {
    private static let rangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        let delta = (calendar.component(.weekday, from: start) + 5) % 7
        return calendar.date(byAdding: .day, value: -delta, to: start) ?? start
    }

    static func title(for monday: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let this = Self.monday(of: now, calendar: calendar)
        let last = calendar.date(byAdding: .day, value: -7, to: this) ?? this
        if calendar.isDate(monday, inSameDayAs: this) { return "This Week" }
        if calendar.isDate(monday, inSameDayAs: last) { return "Last Week" }
        let end = calendar.date(byAdding: .day, value: 6, to: monday) ?? monday
        return "\(rangeFormatter.string(from: monday)) – \(rangeFormatter.string(from: end))"
    }
}

struct FocusStatsSummary {
    struct DayBucket {
        let date: Date
        let minutes: Int
        let isToday: Bool
    }

    let todayCount: Int
    let todayMinutes: Int
    let currentWeekMinutes: Int
    let days: [DayBucket]
    let weekSessionCount: Int
    let weekMinutes: Int
    let maxDayMinutes: Int

    init(sessions: [Session], weekStart: Date, calendar: Calendar = .current) {
        let currentMonday = WeekMath.monday(of: Date(), calendar: calendar)
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        var dayMinutes = Array(repeating: 0, count: 7)
        var todayCount = 0, todayMinutes = 0, currentWeekMinutes = 0, weekSessionCount = 0, weekMinutes = 0
        for session in sessions where session.kind == .tomato {
            let mins = session.minutes
            if calendar.isDateInToday(session.start) { todayCount += 1; todayMinutes += mins }
            if session.start >= currentMonday { currentWeekMinutes += mins }
            if session.start >= weekStart, session.start < weekEnd {
                weekSessionCount += 1
                weekMinutes += mins
                if let offset = calendar.dateComponents([.day], from: weekStart, to: calendar.startOfDay(for: session.start)).day,
                   (0..<7).contains(offset) {
                    dayMinutes[offset] += mins
                }
            }
        }
        self.todayCount = todayCount
        self.todayMinutes = todayMinutes
        self.currentWeekMinutes = currentWeekMinutes
        self.weekSessionCount = weekSessionCount
        self.weekMinutes = weekMinutes
        self.days = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: weekStart).map {
                DayBucket(date: $0, minutes: dayMinutes[offset], isToday: calendar.isDateInToday($0))
            }
        }
        self.maxDayMinutes = max(60, dayMinutes.max() ?? 60)
    }
}
