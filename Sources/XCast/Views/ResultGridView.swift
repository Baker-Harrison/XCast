import AppKit
import SwiftUI
import XCastKit

enum GridEntry: Identifiable {
    case header(id: String, title: String, count: Int)
    case tiles(id: String, items: [ResultItem])

    var id: String {
        switch self {
        case .header(let id, _, _), .tiles(let id, _): return id
        }
    }

    static func entries(for sections: [ResultSection], columns: Int) -> [GridEntry] {
        var entries: [GridEntry] = []
        for section in sections {
            if let title = section.title {
                entries.append(.header(id: "header:\(section.id)", title: title, count: section.items.count))
            }
            for start in stride(from: 0, to: section.items.count, by: columns) {
                let items = Array(section.items[start..<min(start + columns, section.items.count)])
                entries.append(.tiles(id: "tiles:\(items[0].id)", items: items))
            }
        }
        return entries
    }

    static func entryIDsByItem(_ entries: [GridEntry]) -> [String: String] {
        var map: [String: String] = [:]
        for entry in entries {
            if case .tiles(let id, let items) = entry {
                for item in items { map[item.id] = id }
            }
        }
        return map
    }
}

struct ResultGridView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let columns: Int
    @State private var scroller = RowScroller()

    var body: some View {
        let entries = GridEntry.entries(for: viewModel.sections, columns: columns)
        let entryIDs = GridEntry.entryIDsByItem(entries)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: GridMetrics.spacing) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .header(_, let title, let count):
                            HStack(alignment: .firstTextBaseline) {
                                Text(title)
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(count)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(height: GridMetrics.headerHeight, alignment: .leading)
                            .padding(.horizontal, 6)
                        case .tiles(_, let items):
                            HStack(alignment: .top, spacing: 10) {
                                ForEach(items) { item in
                                    tile(item)
                                }
                                ForEach(items.count..<columns, id: \.self) { _ in
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }
                }
                .background(RowScrollerAnchor(scroller: scroller))
                .padding(.horizontal, GridMetrics.horizontalPadding)
                .padding(.vertical, GridMetrics.verticalPadding)
            }
            .onReceive(viewModel.selection.$id.dropFirst()) { id in
                guard let id, let entryID = entryIDs[id], !viewModel.consumeMouseSelection() else { return }
                let isFirst = viewModel.sections.first?.items.first?.id == id
                if let width = scroller.scrollView?.contentView.bounds.width,
                   let frame = GridMetrics.frame(of: id, in: viewModel.sections, columns: columns, width: width),
                   scroller.reveal(frame, contentHeight: GridMetrics.contentHeight(of: viewModel.sections, columns: columns, width: width), margin: GridMetrics.spacing, toTop: isFirst, animated: true) { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(entryID) }
            }
        }
    }

    private func tile(_ item: ResultItem) -> some View {
        SelectableRow(selection: viewModel.selection, itemID: item.id) { isSelected in
            GridTile(item: item, isSelected: isSelected) { action in
                viewModel.select(item)
                viewModel.perform(action, on: item)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onDrag { FileDrag.provider(item.filePath) }
        .onContinuousHover { phase in
            if case .active = phase { viewModel.hover(item) }
        }
        .onTapGesture { viewModel.click(item) }
        .contextMenu {
            ForEach(Array(item.actions.enumerated()), id: \.element.id) { _, action in
                Button(role: action.isDestructive ? .destructive : nil) {
                    viewModel.select(item)
                    viewModel.perform(action, on: item)
                } label: {
                    Label(action.title, systemImage: action.symbol)
                }
            }
        }
    }
}

struct GridTile: View {
    let item: ResultItem
    let isSelected: Bool
    var onAction: (ItemAction) -> Void = { _ in }
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: GridMetrics.captionSpacing) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.28))
                if let path = item.filePath {
                    FilePreviewView(path: path, size: 480, cornerRadius: 0)
                } else {
                    IconView(icon: item.icon, size: 48)
                }
            }
            .aspectRatio(GridMetrics.previewAspectRatio, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if let badge = item.badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.7)))
                        .padding(8)
                }
            }
            .overlay(alignment: .topLeading) {
                if hovering {
                    HStack(spacing: 6) {
                        ForEach(item.actions.filter(\.showsOnHover)) { action in
                            Button { onAction(action) } label: {
                                Image(systemName: action.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(action.isDestructive ? Color.red : Color.white)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(Color.black.opacity(0.72)))
                            }
                            .buttonStyle(.plain)
                            .help(action.shortcut.map { "\(action.title) (\($0.display))" } ?? action.title)
                        }
                    }
                    .padding(8)
                    .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isSelected ? 3 : 1)
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(height: GridMetrics.captionHeight, alignment: .topLeading)
            .padding(.horizontal, 3)
        }
        .padding(GridMetrics.tilePadding)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .onHover { inside in withAnimation(.easeOut(duration: 0.1)) { hovering = inside } }
    }
}
