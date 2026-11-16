import AppKit
import XCastKit
import Combine
import Foundation

enum WeekMath {
    static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        let delta = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -delta, to: start) ?? start
    }

    static func title(for monday: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let this = Self.monday(of: now, calendar: calendar)
        let last = calendar.date(byAdding: .day, value: -7, to: this) ?? this
        if calendar.isDate(monday, inSameDayAs: this) { return "This Week" }
        if calendar.isDate(monday, inSameDayAs: last) { return "Last Week" }
        let end = calendar.date(byAdding: .day, value: 6, to: monday) ?? monday
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: monday)) – \(formatter.string(from: end))"
    }
}
