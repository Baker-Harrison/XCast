import AppKit
import SwiftUI
import XCastKit

struct QuickLookOverlay: View {
    let item: ResultItem
    let path: String
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().fill(Color.black.opacity(0.4))
            VStack(spacing: 12) {
                FilePreviewView(path: path, size: 1400, cornerRadius: 10)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrag { FileDrag.provider(path) }
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                    if let subtitle = item.subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        KeyCap(text: "← →")
                        KeyCap(text: "Space")
                    }
                }
                .foregroundStyle(.white)
            }
            .padding(18)
        }
        .contentShape(Rectangle())
        .onTapGesture { onClose() }
    }
}

struct DetailPaneView: View {
    let item: ResultItem?

    var body: some View {
        if let view = item?.detail?.view {
            view.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let detail = item?.detail {
            VStack(alignment: .leading, spacing: 0) {
                if let path = detail.previewPath {
                    FilePreviewView(path: path, size: 320, cornerRadius: 8)
                        .frame(maxWidth: .infinity, maxHeight: 210)
                        .padding([.horizontal, .top], 14)
                }
                ScrollView {
                    Text(detail.text)
                        .font(detail.isMonospaced ? Font.system(size: 12.5, design: .monospaced) : Font.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(14)
                }
                if !detail.metadata.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 1)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(detail.metadata.enumerated()), id: \.offset) { _, entry in
                            HStack(spacing: 8) {
                                Text(entry.label)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                Text(entry.value)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 11.5))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        } else {
            Color.clear
        }
    }
}

struct ActionPanelView: View {
    let item: ResultItem
    let selectedIndex: Int
    var onHover: (Int) -> Void = { _ in }
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)
            ForEach(Array(item.actions.enumerated()), id: \.element.id) { index, action in
                let selected = index == selectedIndex
                HStack(spacing: 9) {
                    Image(systemName: action.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 16)
                        .foregroundStyle(action.isDestructive ? Color.red : (selected ? Color.primary : Color.secondary))
                    Text(action.title)
                        .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                        .foregroundStyle(action.isDestructive ? Color.red : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    if let shortcut = shortcutText(index: index, action: action) {
                        KeyCap(text: shortcut)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.primary.opacity(0.11) : Color.clear)
                )
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active = phase { onHover(index) }
                }
                .onTapGesture { onSelect(index) }
            }
        }
        .padding(6)
        .frame(width: 280)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.32), radius: 22, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func shortcutText(index: Int, action: ItemAction) -> String? {
        if index == 0 { return "↵" }
        if index == 1 { return "⌘↵" }
        return action.shortcut?.display
    }
}

struct ToastInlineView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: toastSymbol(toast.style))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(toastColor(toast.style))
            Text(toast.message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    private func toastSymbol(_ style: Toast.Style) -> String {
        switch style {
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func toastColor(_ style: Toast.Style) -> Color {
        switch style {
        case .success: return .green
        case .failure: return .red
        case .info: return .accentColor
        }
    }
}
