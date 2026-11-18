import SwiftUI

struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(AgentTheme.subtle))
    }
}

struct SpinningMark: View {
    var size: CGFloat
    var isSpinning: Bool
    @State private var angle = 0.0

    var body: some View {
        ClaudeMark(size: size)
            .rotationEffect(.degrees(angle))
            .onAppear(perform: update)
            .onChange(of: isSpinning) { update() }
    }

    private func update() {
        if isSpinning {
            withAnimation(.linear(duration: 5).repeatForever(autoreverses: false)) { angle = 360 }
        } else {
            withAnimation(.easeOut(duration: 0.3)) { angle = 0 }
        }
    }
}

struct ChipButton<Label: View>: View {
    var isActive = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { label() }
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(isActive || hovering ? AgentTheme.subtle : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct AttachmentChip: View {
    let attachment: AgentAttachment
    var onRemove: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            if attachment.kind == .image, let image = NSImage(contentsOfFile: attachment.path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                Image(systemName: "doc.text")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(AgentTheme.subtle))
            }
            Text(attachment.name)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 140, alignment: .leading)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .opacity(hovering ? 1 : 0.5)
                .help("Remove")
            }
        }
        .padding(3)
        .padding(.trailing, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AgentTheme.subtle))
        .onHover { hovering = $0 }
        .help(attachment.path)
    }
}
