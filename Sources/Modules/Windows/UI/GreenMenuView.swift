import SwiftUI
import XCastKit

struct PopoverShape: Shape {
    var arrowX: CGFloat = 26, arrowH: CGFloat = 8, radius: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        let body = CGRect(x: r.minX, y: r.minY + arrowH, width: r.width, height: r.height - arrowH)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: radius, height: radius))
        p.move(to: CGPoint(x: arrowX - 8, y: body.minY + 0.5))
        p.addLine(to: CGPoint(x: arrowX, y: r.minY))
        p.addLine(to: CGPoint(x: arrowX + 8, y: body.minY + 0.5))
        p.closeSubpath()
        return p
    }
}

struct GreenMenuView: View {
    let commands: [Command]
    let axis: Axis
    let appearance: GreenButtonAppearance
    let enabled: (Command) -> Bool
    let pick: (Command) -> Void

    var body: some View {
        Group {
            switch appearance {
            case .horizontal: HStack(spacing: 2) { items }.padding(.horizontal, 8).padding(.vertical, 6)
            default: VStack(alignment: .leading, spacing: 0) { items }.padding(.vertical, 8).padding(.horizontal, 6).frame(width: appearance == .standard ? 170 : nil)
            }
        }
        .padding(.top, 8)
        .background(PopoverShape().fill(Color(white: 0.155)))
        .overlay(PopoverShape().stroke(Color(white: 0.32), lineWidth: 0.5))
        .padding(1)
    }

    @ViewBuilder var items: some View {
        ForEach(commands) { c in
            if c.kind == .divider {
                if appearance == .horizontal { Rectangle().fill(Color(white: 0.3)).frame(width: 1, height: 18).padding(.horizontal, 3) }
                else { Rectangle().fill(Color(white: 0.3)).frame(height: 1).padding(.horizontal, 9).padding(.vertical, 5) }
            } else {
                GreenMenuRow(cmd: c, axis: axis, appearance: appearance, enabled: enabled(c)) { pick(c) }
            }
        }
    }
}

struct GreenMenuRow: View {
    let cmd: Command, axis: Axis, appearance: GreenButtonAppearance, enabled: Bool, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: { if enabled { action() } }) {
            HStack(spacing: 8) {
                Image(nsImage: CommandIcon.popoverImage(for: cmd, axis: axis, enabled: enabled))
                if appearance == .standard {
                    Text(cmd.name).font(.system(size: 14)).foregroundColor(Color.white.opacity(enabled ? 1 : 0.35))
                    Spacer(minLength: 8)
                }
            }
            .padding(.horizontal, 9).frame(height: appearance == .compact ? 24 : 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover && enabled ? Color.white.opacity(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(cmd.name)
    }
}
