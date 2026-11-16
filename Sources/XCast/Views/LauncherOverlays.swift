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
            Rectangle().fill(Color.black.opacity(0.35))
            VStack(spacing: 10) {
                FilePreviewView(path: path, size: 1400, cornerRadius: 8)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrag { FileDrag.provider(path) }
                HStack(spacing: 8) {
                    Text(item.title).font(.system(size: 13, weight: .semibold))
                    if let subtitle = item.subtitle {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("← → to browse").font(.system(size: 11)).foregroundStyle(.secondary)
                    KeyCap(text: "Space")
                    Text("to close").font(.system(size: 11)).foregroundStyle(.secondary)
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
                        .frame(maxWidth: .infinity, maxHeight: 220)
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
                    Divider().opacity(0.6)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Information")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(detail.metadata.enumerated()), id: \.offset) { _, entry in
                            HStack {
                                Text(entry.label).foregroundStyle(.secondary)
                                Spacer()
                                Text(entry.value).lineLimit(1)
                            }
                            .font(.system(size: 12))
                        }
                    }
                    .padding(14)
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
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 4)
            ForEach(Array(item.actions.enumerated()), id: \.element.id) { index, action in
                HStack(spacing: 10) {
                    Image(systemName: action.symbol)
                        .frame(width: 16)
                        .foregroundColor(action.isDestructive ? .red : .primary)
                    Text(action.title)
                        .foregroundColor(action.isDestructive ? .red : .primary)
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    if let shortcut = shortcutText(index: index, action: action) {
                        KeyCap(text: shortcut)
                    }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(index == selectedIndex ? Color.primary.opacity(0.11) : Color.clear)
                )
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active = phase { onHover(index) }
                }
                .onTapGesture { onSelect(index) }
            }
        }
        .padding(6)
        .frame(width: 320)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1))
        )
    }

    private func shortcutText(index: Int, action: ItemAction) -> String? {
        if index == 0 { return "↵" }
        if index == 1 { return "⌘↵" }
        return action.shortcut?.display
    }
}

struct ToastBar: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toastSymbol(toast.style))
                .foregroundColor(toastColor(toast.style))
            Text(toast.message)
                .lineLimit(1)
            Spacer()
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .frame(height: 40)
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
        case .info: return .blue
        }
    }
}
