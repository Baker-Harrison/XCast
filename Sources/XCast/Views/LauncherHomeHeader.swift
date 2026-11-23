import SwiftUI
import XCastKit

struct WorkspaceDockItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let color: Color
    let shortcutNumber: Int
}

struct LauncherHomeHeader: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !viewModel.livePills.isEmpty {
                liveStrip
            }
            workspaceDock
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var liveStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.livePills) { pill in
                    LivePillChip(pill: pill) { message in
                        viewModel.refresh()
                        if let message { viewModel.showToast(message) }
                    }
                }
            }
        }
    }

    private var workspaceDock: some View {
        let items = viewModel.dockWorkspaces
        return HStack(spacing: 6) {
            ForEach(items) { item in
                WorkspaceDockButton(item: item) {
                    viewModel.openWorkspace(item.id)
                }
            }
        }
    }
}

private struct LivePillChip: View {
    let pill: ModuleLivePill
    let onQuickActionComplete: (String?) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                pill.openAction()
            } label: {
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(pill.tint.opacity(0.18))
                            .frame(width: 24, height: 24)
                        Image(systemName: pill.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(pill.tint)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pill.title)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let subtitle = pill.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let quickAction = pill.quickAction, let symbol = pill.quickActionSymbol {
                Button {
                    let message = quickAction()
                    onQuickActionComplete(message)
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(pill.quickActionHelp ?? "")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, pill.quickAction == nil ? 11 : 7)
        .padding(.vertical, 6)
        .xcastCard(selected: hovering, tint: pill.tint, radius: 10)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.1), value: hovering)
    }
}

private struct WorkspaceDockButton: View {
    let item: WorkspaceDockItem
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    XCastIconBadge(symbol: item.symbol, color: item.color, size: 24)
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .topTrailing) {
                    Text("⌘\(item.shortcutNumber)")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .opacity(hovering ? 1 : 0.7)
                }
                Text(item.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hovering ? .primary : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .xcastCard(selected: hovering, radius: 10)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.1), value: hovering)
    }
}
