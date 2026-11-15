import SwiftUI

/// Things the timer window's views ask the module for.
struct FocusWindowActions {
    var showSettings: @MainActor () -> Void
    var showStats: @MainActor () -> Void
    var showTimer: @MainActor () -> Void
}

/// The timer window: a clock face, two buttons and the session goal.
struct MainView: View {
    @EnvironmentObject private var model: FocusModel
    @Environment(\.colorScheme) private var scheme
    @FocusState private var goalFocused: Bool
    @State private var editingGoal = false
    let actions: FocusWindowActions

    static let size = CGSize(width: 318, height: 524)

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: 30)
            ClockFace(accent: accent, track: track)
                .frame(width: 232, height: 232)
                .padding(.top, 58)

            VStack(spacing: 10) {
                FocusButton(title: model.topButtonTitle, enabled: model.controlsEnabled) {
                    model.pressTop()
                }
                FocusButton(title: model.bottomButtonTitle, enabled: model.controlsEnabled) {
                    model.pressBottom()
                }
            }
            .padding(.top, 36)

            if let problem = model.blockingProblem {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(FocusColor.pink)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
            }

            Spacer(minLength: 0)

            goal
                .padding(.bottom, 26)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .background(background)
        .contextMenu {
            Button("Start Focus") { model.startTomato() }
            Button("Start Break") { model.startShortBreak() }
            Button("Start Long Break") { model.startLongBreak() }
            Divider()
            Button(model.pausedRemaining == nil ? "Pause" : "Resume") { model.togglePause() }
                .disabled(!model.controlsEnabled || model.phase == nil)
            Button("Stop") { model.stop() }
                .disabled(model.phase == nil || !model.controlsEnabled)
            Divider()
            Button("Focus Timer Settings…") { actions.showSettings() }
            Button("Weekly Stats") { actions.showStats() }
        }
    }

    private var header: some View {
        ZStack {
            Text(model.headerTitle)
                .font(.system(size: 12.6))
                .foregroundStyle(scheme == .dark ? Color.white : Color(white: 0.153))
                .lineLimit(1)
                .padding(.horizontal, 78)
        }
    }

    private var goal: some View {
        ZStack {
            if editingGoal {
                TextField("", text: $model.goal)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 16).italic())
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.92) : Color(white: 0.18))
                    .focused($goalFocused)
                    .onSubmit {
                        goalFocused = false
                        editingGoal = false
                    }
                    .onAppear { goalFocused = true }
            } else {
                Text(model.goal.isEmpty ? "Click to set a goal..." : model.goal.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 16).italic())
                    .foregroundStyle(model.goal.isEmpty ? FocusColor.goal : (scheme == .dark ? Color.white.opacity(0.92) : Color(white: 0.18)))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 24)
        .contentShape(Rectangle())
        .onTapGesture { editingGoal = true }
        .padding(.horizontal, 28)
    }

    private var accent: Color {
        if model.accentIsBreak {
            return scheme == .dark ? FocusColor.mint : Color(red: 16 / 255, green: 148 / 255, blue: 126 / 255)
        }
        return FocusColor.pink
    }

    private var track: Color {
        if model.accentIsBreak {
            return scheme == .dark
                ? Color(red: 36 / 255, green: 78 / 255, blue: 70 / 255)
                : Color(red: 226 / 255, green: 247 / 255, blue: 241 / 255)
        }
        return scheme == .dark ? FocusColor.trackDark : FocusColor.trackLight
    }

    private var background: Color {
        scheme == .dark ? Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255) : .white
    }
}

/// The only part of the timer window that changes every second; it listens to the ticker itself.
private struct ClockFace: View {
    @EnvironmentObject private var model: FocusModel
    var accent: Color
    var track: Color
    @State private var pulse = 0

    var body: some View {
        let _ = pulse
        ZStack {
            Ring(progress: model.progress, tint: accent, track: track)
            Text(model.bigTime)
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .foregroundStyle(accent)
                .monospacedDigit()
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .frame(width: 210)
                .opacity(model.pausedRemaining == nil ? 1 : 0.45)
        }
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}

private struct Ring: View {
    var progress: Double
    var tint: Color
    var track: Color

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .stroke(track, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(max(progress, 0)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(progress > 0.002 ? 1 : 0)
                Capsule()
                    .fill(tint)
                    .frame(width: 12, height: 8)
                    .offset(y: -side / 2)
                    .rotationEffect(.degrees(progress * 360))
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

struct FocusButton: View {
    var title: String
    var enabled: Bool = true
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(label)
                .padding(.horizontal, 16)
                .frame(minWidth: 96, minHeight: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(fill)
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.35 : 0.14), radius: 0.6, y: 0.5)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(stroke, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    private var fill: Color {
        scheme == .dark ? Color(white: 0.18) : Color(red: 0.965, green: 0.965, blue: 0.965)
    }

    private var stroke: Color {
        scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.16)
    }

    private var label: Color {
        scheme == .dark ? Color.white.opacity(0.92) : Color(white: 0.12)
    }
}

/// The floating break countdown that stays on screen during breaks.
struct BreakFloaterView: View {
    @EnvironmentObject private var model: FocusModel
    @Environment(\.colorScheme) private var scheme
    let actions: FocusWindowActions

    static let side: CGFloat = 176
    @State private var pulse = 0

    private var tint: Color {
        scheme == .dark ? FocusColor.mint : Color(red: 16 / 255, green: 148 / 255, blue: 126 / 255)
    }

    var body: some View {
        let _ = pulse
        ZStack {
            // Nearly invisible fill so the transparent area still takes clicks and drags.
            RoundedRectangle(cornerRadius: Self.side * 0.3, style: .continuous)
                .fill(Color.black.opacity(0.001))
            RoundedRectangle(cornerRadius: Self.side * 0.3, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            Circle()
                .stroke(tint.opacity(0.25), lineWidth: 4.5)
                .frame(width: 138, height: 138)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.001, model.progress))))
                .stroke(tint, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 138, height: 138)
            VStack(spacing: 1) {
                Text(model.bigTime)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(model.phase == .longBreak ? "LONG BREAK" : "BREAK")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Color.white.opacity(0.75))
            }
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            .frame(width: 112)
        }
        .frame(width: Self.side, height: Self.side)
        .contentShape(Rectangle())
        .onTapGesture { actions.showTimer() }
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}
