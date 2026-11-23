import SwiftUI
import XCastKit

struct FocusWorkspaceView: View {
    @ObservedObject var model: FocusModel
    @State private var tab: Tab = .timer
    @State private var pulse = 0
    @State private var weekStart = WeekMath.monday(of: Date())

    enum Tab: String, CaseIterable {
        case timer = "Timer"
        case stats = "Weekly Stats"
    }

    var body: some View {
        let _ = pulse
        VStack(spacing: 0) {
            tabBar
            if tab == .timer {
                timerContent
            } else {
                statsContent
            }
        }
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            Spacer()

            HStack(spacing: 6) {
                XCastStatusDot(color: model.phase == nil ? .secondary.opacity(0.4) : accent)
                Text(statusSummary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var timerContent: some View {
        HStack(spacing: 20) {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.16), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0, min(1, model.progress))))
                        .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.25), value: model.progress)
                    VStack(spacing: 4) {
                        Text(model.bigTime)
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(model.phase == nil ? Color.primary : accent)
                            .opacity(model.isPaused ? 0.5 : 1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(phaseLabel)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 170)
                }
                .frame(width: 204, height: 204)

                HStack(spacing: 8) {
                    if model.phase == nil {
                        primaryButton("Start Focus", symbol: "play.fill", tint: XCastAccent.focus) {
                            model.startTomato()
                        }
                        secondaryButton("Break", symbol: "cup.and.saucer.fill") {
                            model.startShortBreak()
                        }
                    } else {
                        primaryButton(model.isPaused ? "Resume" : "Pause",
                                      symbol: model.isPaused ? "play.fill" : "pause.fill",
                                      tint: accent) {
                            model.togglePause()
                        }
                        secondaryButton("+5m", symbol: "plus") {
                            model.snoozeFive()
                        }
                        secondaryButton("Stop", symbol: "stop.fill") {
                            model.stop()
                        }
                    }
                }
                .disabled(!model.controlsEnabled)
                .opacity(model.controlsEnabled ? 1 : 0.45)

                if let problem = model.blockingProblem {
                    Text(problem)
                        .font(.system(size: 11))
                        .foregroundStyle(XCastAccent.focus)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: 280)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    XCastSectionHeader("Current Goal")
                    TextField("What are you focusing on?", text: $model.goal)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .xcastCard(radius: 9)
                }

                VStack(alignment: .leading, spacing: 6) {
                    XCastSectionHeader("Quick Start")
                    HStack(spacing: 6) {
                        presetChip("Focus", "\(model.tomatoMinutes)m", tint: XCastAccent.focus) {
                            model.start(.tomato, minutes: model.tomatoMinutes)
                        }
                        presetChip("Deep", "50m", tint: XCastAccent.focus) {
                            model.start(.tomato, minutes: 50)
                        }
                        presetChip("Break", "\(model.shortBreakMinutes)m", tint: XCastAccent.breakTint) {
                            model.start(.shortBreak, minutes: model.shortBreakMinutes)
                        }
                        presetChip("Long", "\(model.longBreakMinutes)m", tint: XCastAccent.breakTint) {
                            model.start(.longBreak, minutes: model.longBreakMinutes)
                        }
                    }
                    .disabled(!model.controlsEnabled)
                    .opacity(model.controlsEnabled ? 1 : 0.45)
                }

                HStack(spacing: 10) {
                    XCastIconBadge(symbol: "hand.raised.fill", color: model.blockingEnabled ? XCastAccent.focus : .gray, size: 28, monochrome: !model.blockingEnabled)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Distraction Blocking")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("\(model.blockedSites.count) websites · \(model.blockedApps.count) apps")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $model.blockingEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .xcastCard(selected: model.blockingEnabled, tint: model.blockingEnabled ? XCastAccent.focus : nil, radius: 10)

                HStack(spacing: 10) {
                    statTile(title: "Today", value: "\(todaySessions.count)", unit: "sessions")
                    statTile(title: "Focus Time", value: formatMinutes(todayMinutes), unit: "today")
                    statTile(title: "This Week", value: formatMinutes(weekMinutes), unit: "total")
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
    }

    private var statsContent: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) }
        let maxMinutes = max(60, days.map { minutes(on: $0) }.max() ?? 60)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(WeekMath.title(for: weekStart))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    navButton("chevron.left") { shiftWeek(-7) }
                    Button("This Week") { weekStart = WeekMath.monday(of: Date()) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .xcastCard(radius: 6)
                    navButton("chevron.right") { shiftWeek(7) }
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days, id: \.self) { day in
                    let mins = minutes(on: day)
                    let fraction = CGFloat(mins) / CGFloat(maxMinutes)
                    let isToday = Calendar.current.isDateInToday(day)
                    VStack(spacing: 6) {
                        Text(mins > 0 ? formatMinutes(mins) : "—")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(mins > 0 ? .secondary : .quaternary)
                        GeometryReader { geo in
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isToday ? XCastAccent.focus : XCastAccent.focus.opacity(0.45))
                                    .frame(height: max(mins > 0 ? 8 : 3, geo.size.height * fraction))
                            }
                        }
                        .frame(height: 165)
                        Text(dayLabel(day))
                            .font(.system(size: 11.5, weight: isToday ? .semibold : .regular))
                            .foregroundStyle(isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(14)
            .xcastCard(radius: 12)

            HStack(spacing: 10) {
                let weekSessions = sessions(in: days)
                let total = weekSessions.reduce(0) { $0 + $1.minutes }
                statTile(title: "Sessions", value: "\(weekSessions.count)", unit: "completed")
                statTile(title: "Total Focus", value: formatMinutes(total), unit: "this week")
                statTile(title: "Daily Avg", value: formatMinutes(total / 7), unit: "per day")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
    }

    private func primaryButton(_ title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(tint))
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .xcastCard(radius: 16)
        }
        .buttonStyle(.plain)
    }

    private func presetChip(_ title: String, _ duration: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(duration)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .xcastCard(tint: tint, radius: 9)
        }
        .buttonStyle(.plain)
    }

    private func statTile(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text(unit)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .xcastCard(radius: 9)
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 24)
                .xcastCard(radius: 6)
        }
        .buttonStyle(.plain)
    }

    private var accent: Color {
        model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus
    }

    private var phaseLabel: String {
        guard let phase = model.phase else { return "Ready" }
        if model.isPaused { return "\(phase.title) · Paused" }
        if model.isOvertime { return "\(phase.title) · Overtime" }
        return phase.title
    }

    private var statusSummary: String {
        guard let phase = model.phase else { return "Idle · \(todaySessions.count) done today" }
        return "\(phase.title) · \(model.bigTime)"
    }

    private var todaySessions: [Session] {
        model.sessions.filter { $0.kind == .tomato && Calendar.current.isDateInToday($0.start) }
    }

    private var todayMinutes: Int { todaySessions.reduce(0) { $0 + $1.minutes } }

    private var weekMinutes: Int {
        let monday = WeekMath.monday(of: Date())
        return model.sessions.filter { $0.kind == .tomato && $0.start >= monday }.reduce(0) { $0 + $1.minutes }
    }

    private func sessions(in days: [Date]) -> [Session] {
        guard let first = days.first, let last = days.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return [] }
        return model.sessions.filter { $0.kind == .tomato && $0.start >= first && $0.start < end }
    }

    private func minutes(on day: Date) -> Int {
        model.sessions.filter { $0.kind == .tomato && Calendar.current.isDate($0.start, inSameDayAs: day) }
            .reduce(0) { $0 + $1.minutes }
    }

    private func shiftWeek(_ delta: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: delta, to: weekStart) ?? weekStart
    }

    private func dayLabel(_ day: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: day)
    }

    private func formatMinutes(_ minutes: Int) -> String {
        if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes)m"
    }
}
