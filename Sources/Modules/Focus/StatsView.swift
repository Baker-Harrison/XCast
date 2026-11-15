import AppKit
import SwiftUI

/// A week of focus sessions and breaks, one row per day.
struct StatsView: View {
    @EnvironmentObject private var model: FocusModel
    @State private var weekStart = WeekMath.monday(of: Date())

    private let dayColumn: CGFloat = 58
    private let rowHeight: CGFloat = 54
    @State private var viewWidth: CGFloat = 920

    private var hourWidth: CGFloat {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) }
        let count = max(1, hourRange(for: portions(in: days)).count)
        return max(72, (viewWidth - 86) / CGFloat(count))
    }
    private let headerHeight: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            chart
        }
        .frame(minWidth: 760, minHeight: 470)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { viewWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, width in viewWidth = width }
        })
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(WeekMath.title(for: weekStart))
                .font(.system(size: 28, weight: .bold))
                .lineLimit(1)
            Spacer()
            HStack(spacing: 6) {
                Button { shift(-7) } label: { Image(systemName: "arrow.left") }
                    .buttonStyle(.bordered)
                Button("Today") { weekStart = WeekMath.monday(of: Date()) }
                    .buttonStyle(.bordered)
                Button { shift(7) } label: { Image(systemName: "arrow.right") }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .frame(minHeight: 52)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var chart: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) }
        let portions = portions(in: days)
        let range = hourRange(for: portions)
        let width = CGFloat(range.count) * hourWidth
        return HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight)
                ForEach(days, id: \.self) { day in
                    Text(dayName(day))
                        .font(.system(size: 13, weight: isToday(day) ? .semibold : .regular))
                        .foregroundStyle(dayColor(day))
                        .frame(width: dayColumn, height: rowHeight, alignment: .leading)
                        .padding(.leading, 14)
                }
            }
            .frame(width: 86, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        HStack(spacing: 0) {
                            ForEach(Array(range), id: \.self) { hour in
                                Text(hourLabel(hour))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(white: 0.62))
                                    .frame(width: hourWidth, height: headerHeight, alignment: .leading)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                    .frame(width: width, height: headerHeight, alignment: .leading)

                    ZStack(alignment: .topLeading) {
                        HStack(spacing: 0) {
                            ForEach(Array(range), id: \.self) { _ in
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(width: 1, height: rowHeight * 7)
                                    .frame(width: hourWidth, alignment: .leading)
                            }
                        }
                        VStack(spacing: 0) {
                            ForEach(days, id: \.self) { day in
                                dayRow(day, portions: portions.filter { Calendar.current.isDate($0.day, inSameDayAs: day) }, range: range)
                                    .frame(width: width, height: rowHeight, alignment: .topLeading)
                            }
                        }
                    }
                    .frame(width: width, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay {
            if portions.isEmpty {
                Text("No focus sessions yet this week.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func dayRow(_ day: Date, portions: [Portion], range: Range<Int>) -> some View {
        let groups = goalGroups(portions)
        return ZStack(alignment: .topLeading) {
            ForEach(groups) { group in
                bracket(group, range: range)
            }
            ForEach(portions.filter { $0.kind != .tomato }) { portion in
                bar(portion, range: range)
            }
            ForEach(portions.filter { $0.kind == .tomato }) { portion in
                bar(portion, range: range)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func bar(_ portion: Portion, range: Range<Int>) -> some View {
        let x = xPos(portion.start, range: range)
        let end = xPos(portion.end, range: range)
        let width = max(10, end - x)
        let pink = portion.kind == .tomato
        return ZStack {
            Capsule()
                .fill(pink ? FocusColor.statsPink : FocusColor.statsMint)
            if width > 24 {
                Text("\(portion.minutes)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: width, height: 22)
        .offset(x: x, y: 4)
    }

    private func bracket(_ group: GoalGroup, range: Range<Int>) -> some View {
        let x = xPos(group.start, range: range)
        let end = xPos(group.end, range: range)
        let width = max(24, end - x)
        let font = NSFont.systemFont(ofSize: 11.5)
        let measured = (group.goal as NSString).size(withAttributes: [.font: font]).width
        let label = min(max(0, width - 22), measured + 4)
        return ZStack {
            BracketShape(gap: label + 12)
                .stroke(FocusColor.statsPink, lineWidth: 1)
            Text(group.goal)
                .font(.system(size: 11.5))
                .foregroundStyle(FocusColor.statsPink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: label)
                .offset(y: 4)
        }
        .frame(width: width, height: 10)
        .offset(x: x, y: 30)
    }

    private func xPos(_ date: Date, range: Range<Int>) -> CGFloat {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        let hours = Double(hour - range.lowerBound) + Double(minute) / 60 + Double(second) / 3600
        return CGFloat(hours) * hourWidth
    }

    private func hourRange(for portions: [Portion]) -> Range<Int> {
        guard !portions.isEmpty else { return 8..<18 }
        let calendar = Calendar.current
        var low = 23
        var high = 0
        for portion in portions {
            low = min(low, calendar.component(.hour, from: portion.start))
            high = max(high, calendar.component(.hour, from: portion.end.addingTimeInterval(-1)))
        }
        var start = max(0, low - 1)
        var end = min(24, high + 2)
        if end - start < 8 {
            let extra = 8 - (end - start)
            start = max(0, start - extra / 2)
            end = min(24, start + 8)
            start = max(0, end - 8)
        }
        return start..<end
    }

    private func portions(in days: [Date]) -> [Portion] {
        let calendar = Calendar.current
        guard let first = days.first, let lastDay = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: lastDay) else { return [] }
        var result: [Portion] = []
        var all = model.sessions
        if let phase = model.phase, let started = model.startedAt, model.endMode != .syncHour {
            all.append(Session(id: UUID(), kind: phase, start: started, end: max(model.now, started.addingTimeInterval(1)), goal: model.goal, completed: false))
        }
        for session in all where session.end > first && session.start < end {
            var cursor = max(session.start, first)
            let limit = min(session.end, end)
            while cursor < limit {
                let day = calendar.startOfDay(for: cursor)
                let next = calendar.date(byAdding: .day, value: 1, to: day) ?? limit
                let sliceEnd = min(next, limit)
                if sliceEnd > cursor {
                    result.append(Portion(day: day, kind: session.kind, start: cursor, end: sliceEnd, goal: session.goal, minutes: max(1, Int((sliceEnd.timeIntervalSince(cursor) / 60).rounded()))))
                }
                cursor = sliceEnd
            }
        }
        return result
    }

    private func goalGroups(_ portions: [Portion]) -> [GoalGroup] {
        var groups: [GoalGroup] = []
        var current: GoalGroup?
        for portion in portions.sorted(by: { $0.start < $1.start }) {
            if portion.kind == .tomato, !portion.goal.isEmpty {
                if var open = current, open.goal == portion.goal {
                    open.end = portion.end
                    current = open
                } else {
                    if let open = current { groups.append(open) }
                    current = GoalGroup(goal: portion.goal, start: portion.start, end: portion.end)
                }
            } else if portion.kind != .tomato, var open = current {
                open.end = max(open.end, portion.end)
                current = open
            } else if portion.kind == .tomato {
                if let open = current { groups.append(open) }
                current = nil
            }
        }
        if let current { groups.append(current) }
        return groups
    }

    private func shift(_ days: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: days, to: weekStart) ?? weekStart
    }

    private func isToday(_ day: Date) -> Bool { Calendar.current.isDateInToday(day) }

    private func dayName(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: day)
    }

    private func dayColor(_ day: Date) -> Color {
        if isToday(day) { return Color(red: 0.02, green: 0.39, blue: 0.96) }
        return Color.primary
    }

    private func hourLabel(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "ha"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date).lowercased()
    }
}

private struct Portion: Identifiable {
    var id: String { "\(day.timeIntervalSince1970)-\(start.timeIntervalSince1970)-\(kind.rawValue)" }
    var day: Date
    var kind: Activity
    var start: Date
    var end: Date
    var goal: String
    var minutes: Int
}

private struct GoalGroup: Identifiable {
    var id: String { "\(goal)-\(start.timeIntervalSince1970)" }
    var goal: String
    var start: Date
    var end: Date
}

private struct BracketShape: Shape {
    var gap: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midX
        let half = min(gap / 2, rect.width / 2 - 6)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: max(rect.minX, mid - half), y: rect.maxY))
        path.move(to: CGPoint(x: min(rect.maxX, mid + half), y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
