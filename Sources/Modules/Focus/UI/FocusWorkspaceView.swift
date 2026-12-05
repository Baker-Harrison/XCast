import SwiftUI
import XCastKit

struct FocusWorkspaceView: View {
    @ObservedObject var model: FocusModel
    @State private var weekStart = WeekMath.monday(of: Date())

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter
    }()

    var body: some View {
        let summary = FocusStatsSummary(sessions: model.sessions, weekStart: weekStart)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $model.selectedTab) {
                    ForEach(FocusTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                Spacer()
                FocusStatusPill(model: model, todayCount: summary.todayCount)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if model.selectedTab == .timer { timerContent(summary) } else { statsContent(summary) }
        }
    }

    private func timerContent(_ summary: FocusStatsSummary) -> some View {
        HStack(spacing: 20) {
            VStack(spacing: 16) {
                FocusClockRingView(model: model)
                if let prompt = model.pendingPrompt {
                    promptCard(prompt)
                } else {
                    HStack(spacing: 8) {
                        if model.phase == nil {
                            primaryButton("Start Focus", symbol: "play.fill", tint: XCastAccent.focus) { model.startTomato() }
                            secondaryButton("Break", symbol: "cup.and.saucer.fill") { model.startShortBreak() }
                        } else {
                            primaryButton(model.isPaused ? "Resume" : "Pause",
                                          symbol: model.isPaused ? "play.fill" : "pause.fill",
                                          tint: accent) { model.togglePause() }
                            secondaryButton("+5m", symbol: "plus") { model.snoozeFive() }
                            secondaryButton("Stop", symbol: "stop.fill") { model.stop() }
                        }
                    }
                    .disabled(!model.controlsEnabled)
                    .opacity(model.controlsEnabled ? 1 : 0.45)
                }
                if let problem = model.blockingProblem {
                    Text(problem).font(.system(size: 11)).foregroundStyle(XCastAccent.focus).multilineTextAlignment(.center)
                }
            }
            .frame(width: 280)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    XCastSectionHeader("Current Goal")
                    TextField("What are you focusing on?", text: $model.goal)
                        .textFieldStyle(.plain).font(.system(size: 13))
                        .padding(.horizontal, 12).padding(.vertical, 9).xcastCard(radius: 9)
                }
                VStack(alignment: .leading, spacing: 6) {
                    XCastSectionHeader("Quick Start")
                    HStack(spacing: 6) {
                        presetChip("Focus", "\(model.tomatoMinutes)m", tint: XCastAccent.focus) { model.start(.tomato, minutes: model.tomatoMinutes) }
                        presetChip("Deep", "50m", tint: XCastAccent.focus) { model.start(.tomato, minutes: 50) }
                        presetChip("Break", "\(model.shortBreakMinutes)m", tint: XCastAccent.breakTint) { model.start(.shortBreak, minutes: model.shortBreakMinutes) }
                        presetChip("Long", "\(model.longBreakMinutes)m", tint: XCastAccent.breakTint) { model.start(.longBreak, minutes: model.longBreakMinutes) }
                    }
                    .disabled(!model.controlsEnabled)
                    .opacity(model.controlsEnabled ? 1 : 0.45)
                }
                HStack(spacing: 10) {
                    XCastIconBadge(symbol: "hand.raised.fill", color: model.blockingEnabled ? XCastAccent.focus : .gray, size: 28, monochrome: !model.blockingEnabled)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Distraction Blocking").font(.system(size: 12.5, weight: .semibold))
                        Text("\(model.blockedSites.count) websites · \(model.blockedApps.count) apps").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $model.blockingEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .xcastCard(selected: model.blockingEnabled, tint: model.blockingEnabled ? XCastAccent.focus : nil, radius: 10)

                HStack(spacing: 10) {
                    statTile("Today", "\(summary.todayCount)", "sessions")
                    statTile("Focus Time", formatMinutes(summary.todayMinutes), "today")
                    statTile("This Week", formatMinutes(summary.currentWeekMinutes), "total")
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 18).padding(.bottom, 14)
    }

    private func promptCard(_ prompt: Prompt) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 3) {
                Text(prompt.title).font(.system(size: 13, weight: .semibold))
                Text(prompt.detail).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 6) {
                primaryButton(prompt.primary, symbol: "play.fill", tint: accent) { model.respond(.primary) }
                secondaryButton("+5m", symbol: "plus") { model.respond(.snooze) }
                secondaryButton("Stop", symbol: "stop.fill") { model.respond(.stop) }
            }
        }
        .padding(12).xcastCard(selected: true, tint: accent, radius: 12)
    }

    private func statsContent(_ summary: FocusStatsSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(WeekMath.title(for: weekStart)).font(.system(size: 15, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    navButton("chevron.left") { shiftWeek(-7) }
                    Button("This Week") { weekStart = WeekMath.monday(of: Date()) }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 5).xcastCard(radius: 6)
                    navButton("chevron.right") { shiftWeek(7) }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(summary.days, id: \.date) { day in
                    let fraction = CGFloat(day.minutes) / CGFloat(summary.maxDayMinutes)
                    VStack(spacing: 6) {
                        Text(day.minutes > 0 ? formatMinutes(day.minutes) : "—")
                            .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                            .foregroundStyle(day.minutes > 0 ? .secondary : .quaternary)
                        GeometryReader { geo in
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(day.isToday ? XCastAccent.focus : XCastAccent.focus.opacity(0.45))
                                    .frame(height: max(day.minutes > 0 ? 8 : 3, geo.size.height * fraction))
                            }
                        }
                        .frame(height: 165)
                        Text(Self.dayFormatter.string(from: day.date))
                            .font(.system(size: 11.5, weight: day.isToday ? .semibold : .regular))
                            .foregroundStyle(day.isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(14).xcastCard(radius: 12)

            HStack(spacing: 10) {
                statTile("Sessions", "\(summary.weekSessionCount)", "completed")
                statTile("Total Focus", formatMinutes(summary.weekMinutes), "this week")
                statTile("Daily Avg", formatMinutes(summary.weekMinutes / 7), "per day")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.bottom, 14)
    }

    private func primaryButton(_ title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(tint))
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.primary).padding(.horizontal, 11).padding(.vertical, 8).xcastCard(radius: 16)
        }
        .buttonStyle(.plain)
    }

    private func presetChip(_ title: String, _ duration: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(duration).font(.system(size: 13.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.primary)
                Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).xcastCard(tint: tint, radius: 9)
        }
        .buttonStyle(.plain)
    }

    private func statTile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
            Text(value).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.primary)
            Text(unit).font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9).xcastCard(radius: 9)
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary).frame(width: 26, height: 24).xcastCard(radius: 6)
        }
        .buttonStyle(.plain)
    }

    private var accent: Color { model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus }
    private func shiftWeek(_ delta: Int) { weekStart = Calendar.current.date(byAdding: .day, value: delta, to: weekStart) ?? weekStart }
    private func formatMinutes(_ m: Int) -> String { m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m" }
}

private struct FocusClockRingView: View {
    @ObservedObject var model: FocusModel
    @State private var pulse = 0

    private var accent: Color { model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus }
    private var phaseLabel: String {
        guard let phase = model.phase else { return "Ready" }
        if model.isPaused { return "\(phase.title) · Paused" }
        return model.isOvertime ? "\(phase.title) · Overtime" : phase.title
    }

    var body: some View {
        let _ = pulse
        ZStack {
            Circle().stroke(accent.opacity(0.16), lineWidth: 5)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, model.progress))))
                .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.25), value: model.progress)
            VStack(spacing: 4) {
                Text(model.bigTime)
                    .font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(model.phase == nil ? Color.primary : accent)
                    .opacity(model.isPaused ? 0.5 : 1).lineLimit(1).minimumScaleFactor(0.5)
                Text(phaseLabel).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 170)
        }
        .frame(width: 204, height: 204)
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}

private struct FocusStatusPill: View {
    @ObservedObject var model: FocusModel
    let todayCount: Int
    @State private var pulse = 0

    var body: some View {
        let _ = pulse
        let accent = model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus
        let text = model.phase.map { "\($0.title) · \(model.bigTime)" } ?? "Idle · \(todayCount) done today"
        HStack(spacing: 6) {
            XCastStatusDot(color: model.phase == nil ? .secondary.opacity(0.4) : accent)
            Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
        }
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}
