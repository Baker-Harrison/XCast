import SwiftUI
import XCastKit

struct ResultGridView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let columns: Int

    var body: some View {
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: max(1, columns))
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            HStack(alignment: .firstTextBaseline) {
                                Text(title).font(.system(size: 12, weight: .semibold))
                                Text("\(section.items.count)").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                            }.padding(.horizontal, 6)
                        }
                        LazyVGrid(columns: gridCols, spacing: 10) {
                            ForEach(section.items) { item in
                                SelectableRow(selection: viewModel.selection, itemID: item.id) { isSelected in
                                    GridTile(item: item, isSelected: isSelected) { action in viewModel.select(item); viewModel.perform(action, on: item) }
                                }
                                .id(item.id).modifier(ResultItemInteraction(item: item, viewModel: viewModel))
                            }
                        }
                    }
                }.padding(12)
            }
            .onReceive(viewModel.selection.$id.dropFirst()) { id in
                guard let id, !viewModel.consumeMouseSelection() else { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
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
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.28))
                if let path = item.filePath { FilePreviewView(path: path, size: 480, cornerRadius: 0) }
                else { IconView(icon: item.icon, size: 48) }
            }
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if let badge = item.badge {
                    Text(badge).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.black.opacity(0.7))).padding(8)
                }
            }
            .overlay(alignment: .topLeading) {
                if hovering {
                    HStack(spacing: 6) {
                        ForEach(item.actions.filter(\.showsOnHover)) { action in
                            Button { onAction(action) } label: {
                                Image(systemName: action.symbol).font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(action.isDestructive ? Color.red : Color.white)
                                    .frame(width: 28, height: 28).background(Circle().fill(Color.black.opacity(0.72)))
                            }.buttonStyle(.plain).help(action.shortcut.map { "\(action.title) (\($0.display))" } ?? action.title)
                        }
                    }.padding(8).transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isSelected ? 3 : 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let sub = item.subtitle { Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }.frame(height: 32, alignment: .topLeading).padding(.horizontal, 3)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear))
        .onHover { inside in withAnimation(.easeOut(duration: 0.1)) { hovering = inside } }
    }
}
