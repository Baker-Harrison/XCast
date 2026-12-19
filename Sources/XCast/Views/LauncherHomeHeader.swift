import SwiftUI
import XCastKit

struct WorkspaceDockItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let activity: ModuleLivePill?
}

struct LauncherHomeHeader: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(viewModel.dockWorkspaces) { item in
                QuickControlButton(item: item) { viewModel.openWorkspace(item.id) }
                    .contextMenu {
                        if let activity = item.activity {
                            Button(activity.title) { activity.openAction() }
                            if let quickAction = activity.quickAction, let title = activity.quickActionHelp {
                                Button(title) {
                                    let message = quickAction()
                                    viewModel.refresh()
                                    if let message { viewModel.showToast(message) }
                                }
                            }
                        }
                    }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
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
                    Image(systemName: item.activity?.symbol ?? item.symbol).font(.system(size: 17, weight: .medium)).symbolRenderingMode(.monochrome)
                        .foregroundStyle(hovering ? XCastSurface.invertedInk(for: colorScheme) : Color.primary)
                }
                .overlay(alignment: .topTrailing) {
                    if let activity = item.activity, item.id != "media" {
                        XCastStatusDot(color: activity.tint, size: 8)
                    }
                }
                .scaleEffect(hovering ? 1.05 : 1.0)
                Text(item.title).font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(hovering ? Color.primary : XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.activity.map { [$0.title, $0.subtitle].compactMap { $0 }.joined(separator: " · ") } ?? item.title)
        .accessibilityValue(item.activity?.title ?? "")
        .onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
    }
}
