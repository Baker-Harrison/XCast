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
        HStack(spacing: 0) {
            ForEach(viewModel.dockWorkspaces) { item in
                QuickControlButton(item: item) { viewModel.openWorkspace(item.id) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

struct LauncherActivities: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        HStack(spacing: 10) {
            if let first = viewModel.livePills.first {
                LivePillChip(pill: first, onQuickActionComplete: complete)
            }
            if viewModel.livePills.count > 1 {
                Menu {
                    ForEach(viewModel.livePills.dropFirst()) { pill in
                        Button { pill.openAction() } label: {
                            Label(pill.title, systemImage: pill.symbol)
                        }
                        if let action = pill.quickAction, let help = pill.quickActionHelp {
                            Button(help) { complete(action()) }
                        }
                    }
                } label: {
                    Text("+\(viewModel.livePills.count - 1)")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("More activities")
            }
        }
    }

    private func complete(_ message: String?) {
        viewModel.refresh()
        if let message { viewModel.showToast(message) }
    }
}

private struct LivePillChip: View {
    let pill: ModuleLivePill
    let onQuickActionComplete: (String?) -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 9) {
            Button { pill.openAction() } label: {
                HStack(spacing: 8) {
                    Image(systemName: pill.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(pill.moduleID == "media" ? Color.primary : pill.tint)
                        .frame(width: 18)
                    Text(pill.title).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(.primary).lineLimit(1)
                    if let subtitle = pill.subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(pill.title)

            if let quickAction = pill.quickAction, let symbol = pill.quickActionSymbol {
                Button { onQuickActionComplete(quickAction()) } label: {
                    Image(systemName: symbol).font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(XCastSurface.invertedFill(for: colorScheme)))
                }
                .buttonStyle(.plain).help(pill.quickActionHelp ?? "")
            }
        }
        .padding(.horizontal, 7).frame(height: 32)
        .background(Capsule().fill(hovering ? XCastSurface.hoverFill(for: colorScheme) : Color.clear))
        .onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct QuickControlButton: View {
    let item: WorkspaceDockItem
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle().fill(hovering ? XCastSurface.invertedFill(for: colorScheme) : XCastSurface.control(for: colorScheme))
                        .frame(width: 40, height: 40)
                    Image(systemName: item.symbol).font(.system(size: 17, weight: .medium)).symbolRenderingMode(.monochrome)
                        .foregroundStyle(hovering ? XCastSurface.invertedInk(for: colorScheme) : Color.primary)
                }
                .scaleEffect(hovering ? 1.06 : 1.0)
                Text(item.title).font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(hovering ? Color.primary : XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("\(item.title) (⌘\(item.shortcutNumber))")
        .onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
    }
}
