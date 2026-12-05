import SwiftUI

struct BreakFloaterView: View {
    @EnvironmentObject private var model: FocusModel
    @Environment(\.colorScheme) private var scheme
    let onOpen: () -> Void

    static let side: CGFloat = 176
    @State private var pulse = 0

    private var tint: Color {
        scheme == .dark ? FocusColor.mint : Color(red: 16 / 255, green: 148 / 255, blue: 126 / 255)
    }

    var body: some View {
        let _ = pulse
        ZStack {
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
        .onTapGesture { onOpen() }
        .onReceive(model.ticker) { _ in pulse &+= 1 }
    }
}
