import SwiftUI
import AppKit

// Calendar / weather building blocks used by the Time and Weather sections.

struct MonthGrid: View {
    @Binding var offset: Int
    let today: Date

    var body: some View {
        let cal = Calendar.current
        let month = cal.date(byAdding: .month, value: offset, to: cal.date(from: cal.dateComponents([.year, .month], from: today))!)!
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let firstWeekday = cal.component(.weekday, from: month)
        let lead = (firstWeekday - cal.firstWeekday + 7) % 7
        let symbols = Array(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortStandaloneWeekdaySymbols[..<(cal.firstWeekday - 1)])
        let cells: [Int?] = Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }

        VStack(spacing: 6) {
            HStack {
                Text(month, format: .dateTime.month(.wide).year()).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { offset -= 1 } label: { Image(systemName: "chevron.left") }
                Button { offset = 0 } label: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                Button { offset += 1 } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let isToday = offset == 0 && d == cal.component(.day, from: today)
                        Text("\(d)")
                            .font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit())
                            .frame(width: 22, height: 20)
                            .background(Circle().fill(isToday ? Color.accentColor : .clear))
                            .foregroundStyle(isToday ? Color.white : .primary)
                    } else {
                        Text("").frame(width: 22, height: 20)
                    }
                }
            }
        }
    }
}
struct EventRow: View {
    let event: CalendarEvent
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(Palette.hex(event.colorHex)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12)).lineLimit(1)
                Text(timeText).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private var timeText: String {
        let day = Calendar.current.isDateInToday(event.start) ? "Today"
            : Calendar.current.isDateInTomorrow(event.start) ? "Tomorrow"
            : event.start.formatted(.dateTime.weekday(.abbreviated))
        if event.isAllDay { return "\(day) · All day" }
        return "\(day) · \(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
    }
}

struct TempRangeBar: View {
    let low: Double, high: Double, min: Double, max: Double
    var body: some View {
        GeometryReader { g in
            let span = Swift.max(max - min, 1)
            let x0 = CGFloat((low - min) / span) * g.size.width
            let x1 = CGFloat((high - min) / span) * g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(LinearGradient(colors: [Palette.netIn, Palette.warn, Palette.netOut], startPoint: .leading, endPoint: .trailing))
                    .frame(width: Swift.max(4, x1 - x0))
                    .offset(x: x0)
            }
        }
        .frame(height: 4)
    }
}
