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
        VStack(alignment: .leading, spacing: 8) {
            if !viewModel.livePills.isEmpty {
                liveStrip
            }
            workspaceRail
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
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
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private var workspaceRail: some View {
        HStack(spacing: 2) {
            ForEach(viewModel.dockWorkspaces) { item in
                WorkspaceRailTab(item: item) {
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Button {
                pill.openAction()
            } label: {
                HStack(spacing: 7) {
                    XCastStatusDot(color: pill.tint, size: 6.5)
                    Text(pill.title)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let subtitle = pill.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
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
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.82))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(XCastSurface.selectionFill(for: colorScheme)))
                }
                .buttonStyle(.plain)
                .help(pill.quickActionHelp ?? "")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, pill.quickAction == nil ? 11 : 5)
        .padding(.vertical, 5)
        .xcastGlassCapsule(interactive: true)
        .onHover { hovering = $0 }
        .scaleEffect(hovering ? 1.01 : 1.0)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct WorkspaceRailTab: View {
    let item: WorkspaceDockItem
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                Image(systemName: item.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(hovering ? .primary : .secondary)
                Text(item.title)
                    .font(.system(size: 12, weight: hovering ? .medium : .regular))
                    .foregroundStyle(hovering ? .primary : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: XCastMetrics.controlRadius, style: .continuous)
                    .fill(hovering ? XCastSurface.hoverFill(for: colorScheme) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: XCastMetrics.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("\(item.title) (⌘\(item.shortcutNumber))")
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
