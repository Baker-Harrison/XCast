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
        VStack(alignment: .leading, spacing: 12) {
            if !viewModel.livePills.isEmpty {
                liveStrip
            }
            quickControls
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 14)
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
            .padding(.vertical, 2)
        }
    }

    private var quickControls: some View {
        HStack(spacing: 0) {
            ForEach(viewModel.dockWorkspaces) { item in
                QuickControlButton(item: item) {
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
        HStack(spacing: 9) {
            Button {
                pill.openAction()
            } label: {
                HStack(spacing: 8) {
                    XCastStatusDot(color: pill.tint, size: 7)
                    Text(pill.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let subtitle = pill.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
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
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(XCastSurface.invertedFill(for: colorScheme)))
                }
                .buttonStyle(.plain)
                .help(pill.quickActionHelp ?? "")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, pill.quickAction == nil ? 13 : 6)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(XCastSurface.elevated(for: colorScheme))
        )
        .overlay(
            Capsule()
                .strokeBorder(hovering ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
        )
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct QuickControlButton: View {
    let item: WorkspaceDockItem
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(hovering ? XCastSurface.invertedFill(for: colorScheme) : XCastSurface.control(for: colorScheme))
                        .frame(width: 40, height: 40)
                    Image(systemName: item.symbol)
                        .font(.system(size: 16, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(hovering ? XCastSurface.invertedInk(for: colorScheme) : Color.primary)
                }
                .scaleEffect(hovering ? 1.06 : 1.0)

                Text(item.title)
                    .font(.system(size: 11.5, weight: hovering ? .semibold : .medium))
                    .foregroundStyle(hovering ? Color.primary : XCastSurface.secondaryInk(for: colorScheme))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(item.title) (⌘\(item.shortcutNumber))")
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.16, extraBounce: 0), value: hovering)
    }
}
