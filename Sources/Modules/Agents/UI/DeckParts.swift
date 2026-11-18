import SwiftUI

struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(AgentTheme.subtle))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(AgentTheme.hairline))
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
            withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { angle = 360 }
        } else {
            withAnimation(.easeOut(duration: 0.4)) { angle = 0 }
        }
    }
}

struct StatusGlyph: View {
    let attention: Attention
    let state: AgentRunState
    @State private var pulsing = false

    var body: some View {
        ZStack {
            switch attention {
            case .working:
                SpinningMark(size: 13, isSpinning: true)
            case .needsYou:
                Circle().fill(Color.orange.opacity(0.25)).frame(width: 14, height: 14)
                    .scaleEffect(pulsing ? 1.25 : 0.8).opacity(pulsing ? 0 : 1)
                Circle().fill(state == .failed ? Color.red : Color.orange).frame(width: 8, height: 8)
            case .review:
                Circle().fill(AgentTheme.accent).frame(width: 8, height: 8)
            case .recent:
                Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5).frame(width: 8, height: 8)
            case .done, .archived:
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
        .onAppear {
            guard attention == .needsYou else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulsing = true }
        }
        .accessibilityLabel(attention.title)
    }
}

struct StatusPill: View {
    let attention: Attention

    var body: some View {
        Text(attention.title)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Capsule().fill(AgentTheme.color(for: attention).opacity(0.16)))
            .foregroundStyle(AgentTheme.color(for: attention))
    }
}

struct OptionsChip: View {
    @Binding var options: LaunchOptions
    let catalog: AgentModelCatalog
    @ObservedObject var preferences: AgentPreferences
    @Binding var isOpen: Bool

    var body: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 5) {
                ClaudeMark(size: 12)
                Text(catalog.displayName(for: options.model)).foregroundStyle(.primary)
                Text(options.effort.title).foregroundStyle(.secondary)
                if options.ultracode { Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(AgentTheme.accent) }
                if options.speed == .fast { Image(systemName: "bolt.fill").foregroundStyle(.yellow) }
                Image(systemName: options.permissionMode.symbol).foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(AgentTheme.subtle))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Model, reasoning, ultracode and permissions")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ModelPickerView(options: $options, catalog: catalog, preferences: preferences)
        }
    }
}

struct FolderChip: View {
    let folder: String?
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "folder.fill").foregroundStyle(AgentTheme.claude)
                Text(folder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Choose folder")
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.tertiary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(isActive ? AgentTheme.accent.opacity(0.22) : AgentTheme.subtle))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(folder.map { ($0 as NSString).abbreviatingWithTildeInPath + " · ⌘O to change" } ?? "Choose a folder (⌘O)")
    }
}
