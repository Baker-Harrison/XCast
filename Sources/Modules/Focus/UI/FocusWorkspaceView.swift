import SwiftUI
import XCastKit

struct FocusWorkspaceView: View {
    @ObservedObject var model: FocusModel
    @Environment(\.finishWorkspace) private var finish
    @State private var weekStart = WeekMath.monday(of: Date())
    @State private var selectedPreset = "Focus"
    @State private var customMinutes: Int?
    @State private var activity = Activity.tomato
    private static let dayFormatter: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE"; return f }()
    private var accent: Color { model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus }

    var body: some View {
        let summary = FocusStatsSummary(sessions: model.sessions, weekStart: weekStart)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $model.selectedTab) { ForEach(FocusTab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 220)
                Spacer(); FocusStatusPill(model: model, todayCount: summary.todayCount)
            }.padding(.horizontal, 16).padding(.vertical, 10)
            if model.selectedTab == .timer { timerContent } else { statsContent(summary) }
        }
    }

    private var timerContent: some View {
        let minutes = customMinutes ?? model.tomatoMinutes
        return VStack(spacing: 16) {
            Spacer(minLength: 0)
            if let prompt = model.pendingPrompt {
                VStack(spacing: 10) {
                    VStack(spacing: 3) { Text(prompt.title).font(.system(size: 13, weight: .semibold)); Text(prompt.detail).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    HStack(spacing: 6) { pillButton(prompt.primary, symbol: "play.fill", tint: accent) { model.respond(.primary) }; pillButton("+5m", symbol: "plus") { model.respond(.snooze) }; pillButton("Stop", symbol: "stop.fill") { model.respond(.stop) } }
                }.padding(12).xcastCard(selected: true, tint: accent, radius: 12)
            } else if model.phase != nil {
                FocusRingView(model: model)
                HStack(spacing: 12) {
                    pillButton(model.isPaused ? "Resume" : "Pause", symbol: model.isPaused ? "play.fill" : "pause.fill", tint: accent) { model.togglePause() }
                    pillButton("+5m", symbol: "plus") { model.snoozeFive() }; pillButton("Stop", symbol: "stop.fill") { model.stop() }
                }.disabled(!model.controlsEnabled)
            } else {
                Text("\(minutes):00").font(.system(size: 62, weight: .semibold)).monospacedDigit().tracking(-2)
                HStack(spacing: 8) { duration("Focus", .tomato, model.tomatoMinutes); duration("Deep", .tomato, 50); duration("Break", .shortBreak, model.shortBreakMinutes); duration("Long", .longBreak, model.longBreakMinutes) }
                TextField("Optional goal", text: $model.goal).textFieldStyle(.plain).font(.system(size: 14)).padding(12).xcastCard(radius: 10)
                HStack {
                    Toggle("Block distractions", isOn: $model.blockingEnabled).toggleStyle(.switch).controlSize(.small); Spacer()
                    Button { model.start(activity, minutes: minutes); finish() } label: {
                        Text("Start " + activity.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(XCastSurface.invertedInk)
                            .padding(.horizontal, 19).padding(.vertical, 10).background(Capsule().fill(XCastSurface.invertedFill))
                    }.buttonStyle(.plain).disabled(!model.controlsEnabled)
                }
            }
            if let problem = model.blockingProblem { Text(problem).font(.caption).foregroundStyle(.red) }
            Spacer(minLength: 0)
        }.padding(.horizontal, 24).padding(.bottom, 12)
    }

    private func duration(_ title: String, _ phase: Activity, _ minutes: Int) -> some View {
        let sel = selectedPreset == title
        return Button { selectedPreset = title; customMinutes = minutes; activity = phase } label: {
            VStack(spacing: 2) { Text("\(minutes)m").font(.system(size: 14, weight: .semibold)); Text(title).font(.system(size: 12)) }
                .frame(maxWidth: .infinity).padding(.vertical, 8).foregroundStyle(sel ? XCastSurface.invertedInk : Color.primary)
                .background(RoundedRectangle(cornerRadius: 11).fill(sel ? XCastSurface.invertedFill : XCastSurface.control))
        }.buttonStyle(.plain)
    }

    private func statsContent(_ summary: FocusStatsSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(WeekMath.title(for: weekStart)).font(.system(size: 15, weight: .semibold)); Spacer()
                HStack(spacing: 4) {
                    navButton("chevron.left") { shiftWeek(-7) }
                    Button("This Week") { weekStart = WeekMath.monday(of: Date()) }.buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 9).padding(.vertical, 5).xcastCard(radius: 6)
                    navButton("chevron.right") { shiftWeek(7) }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(summary.days, id: \.date) { day in
                    VStack(spacing: 6) {
                        Text(day.minutes > 0 ? XCastFormat.durationMinutes(day.minutes) : "—").font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(day.minutes > 0 ? .secondary : .quaternary)
                        GeometryReader { geo in
                            VStack { Spacer(minLength: 0); RoundedRectangle(cornerRadius: 6, style: .continuous).fill(day.isToday ? XCastAccent.focus : XCastAccent.focus.opacity(0.45)).frame(height: max(day.minutes > 0 ? 8 : 3, geo.size.height * CGFloat(day.minutes) / CGFloat(summary.maxDayMinutes))) }
                        }.frame(height: 128)
                        Text(Self.dayFormatter.string(from: day.date)).font(.system(size: 11.5, weight: day.isToday ? .semibold : .regular)).foregroundStyle(day.isToday ? .primary : .secondary)
                    }.frame(maxWidth: .infinity)
                }
            }.padding(14).xcastCard(radius: 12)
            HStack(spacing: 10) {
                statTile("Sessions", "\(summary.weekSessionCount)", "completed")
                statTile("Total Focus", XCastFormat.durationMinutes(summary.weekMinutes), "this week")
                statTile("Daily Avg", XCastFormat.durationMinutes(summary.weekMinutes / 7), "per day")
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 18).padding(.bottom, 14)
    }

    private func pillButton(_ title: String, symbol: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: tint == nil ? 5 : 6) { Image(systemName: symbol).font(.system(size: tint == nil ? 10.5 : 11, weight: .semibold)); Text(title).font(.system(size: tint == nil ? 12 : 12.5, weight: tint == nil ? .medium : .semibold)) }
                .foregroundStyle(tint == nil ? Color.primary : .white).padding(.horizontal, tint == nil ? 11 : 14).padding(.vertical, 8)
                .background { if let tint { Capsule().fill(tint) } }.xcastCard(radius: tint == nil ? 16 : 0)
        }.buttonStyle(.plain)
    }

    private func statTile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
            Text(value).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(unit).font(.system(size: 10.5)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9).xcastCard(radius: 9)
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 26, height: 24).xcastCard(radius: 6) }.buttonStyle(.plain)
    }

    private func shiftWeek(_ delta: Int) { weekStart = Calendar.current.date(byAdding: .day, value: delta, to: weekStart) ?? weekStart }
}

struct FocusRingView: View {
    static let floaterSide: CGFloat = 176
    @ObservedObject var model: FocusModel
    var floaterOnOpen: (() -> Void)? = nil
    @State private var pulse = 0

    private var isFloater: Bool { floaterOnOpen != nil }
    private var accent: Color { isFloater ? XCastAccent.breakTint : (model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus) }
    private var phaseLabel: String {
        if isFloater { return model.phase == .longBreak ? "LONG BREAK" : "BREAK" }
        guard let phase = model.phase else { return "Ready" }
        return model.isPaused ? "\(phase.title) · Paused" : model.isOvertime ? "\(phase.title) · Overtime" : phase.title
    }

    var body: some View {
        let _ = pulse, ringSize: CGFloat = isFloater ? 138 : 204
        ZStack {
            if isFloater {
                RoundedRectangle(cornerRadius: Self.floaterSide * 0.3, style: .continuous).fill(Color.black.opacity(0.001))
                RoundedRectangle(cornerRadius: Self.floaterSide * 0.3, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }
            Circle().stroke(accent.opacity(isFloater ? 0.25 : 0.16), lineWidth: isFloater ? 4.5 : 5).frame(width: ringSize, height: ringSize)
            Circle().trim(from: 0, to: CGFloat(max(isFloater ? 0.001 : 0, min(1, model.progress))))
                .stroke(accent, style: StrokeStyle(lineWidth: isFloater ? 4.5 : 5, lineCap: .round))
                .rotationEffect(.degrees(-90)).frame(width: ringSize, height: ringSize).animation(.easeOut(duration: 0.25), value: model.progress)
            VStack(spacing: isFloater ? 1 : 4) {
                Text(model.bigTime).font(.system(size: isFloater ? 40 : 46, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(isFloater ? .white : (model.phase == nil ? Color.primary : accent)).opacity(model.isPaused ? 0.5 : 1).lineLimit(1).minimumScaleFactor(0.5)
                Text(phaseLabel).font(.system(size: isFloater ? 11 : 11.5, weight: .semibold)).tracking(isFloater ? 1.2 : 0).foregroundStyle(isFloater ? Color.white.opacity(0.75) : .secondary)
            }.shadow(color: isFloater ? .black.opacity(0.45) : .clear, radius: 3, y: 1).frame(width: isFloater ? 112 : 170)
        }.frame(width: isFloater ? Self.floaterSide : 204, height: isFloater ? Self.floaterSide : 204).contentShape(Rectangle())
            .onTapGesture { floaterOnOpen?() }.onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}

private struct FocusStatusPill: View {
    @ObservedObject var model: FocusModel
    let todayCount: Int
    @State private var pulse = 0
    var body: some View {
        let _ = pulse, accent = model.accentIsBreak ? XCastAccent.breakTint : XCastAccent.focus
        HStack(spacing: 6) {
            XCastStatusDot(color: model.phase == nil ? .secondary.opacity(0.4) : accent)
            Text(model.phase.map { "\($0.title) · \(model.bigTime)" } ?? "Idle · \(todayCount) done today").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
        }.onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}
