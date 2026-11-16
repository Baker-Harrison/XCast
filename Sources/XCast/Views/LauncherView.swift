import AppKit
import SwiftUI
import XCastKit

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let editor = viewModel.currentScreen.hostedEditor {
                EditorContainer(editor: editor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().opacity(0.6)
                EditorFooterView(viewModel: viewModel, editor: editor)
            } else {
                searchBar
                Divider().opacity(0.6)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().opacity(0.6)
                FooterView(viewModel: viewModel)
            }
        }
        .frame(width: viewModel.contentSize.width, height: viewModel.contentSize.height)
        .overlay(alignment: .bottomTrailing) {
            if viewModel.isActionPanelOpen, let item = viewModel.selectedItem {
                ActionPanelView(item: item, selectedIndex: viewModel.actionPanelIndex,
                                onHover: { viewModel.hoverAction($0) }) { index in
                    viewModel.actionPanelIndex = index
                    viewModel.performActionPanelSelection()
                }
                .padding(.trailing, 10)
                .padding(.bottom, 46)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .bottomTrailing)))
            }
        }
        .overlay {
            if viewModel.isPreviewOpen, let item = viewModel.selectedItem, let path = item.filePath {
                QuickLookOverlay(item: item, path: path) { viewModel.closePreview() }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: viewModel.isActionPanelOpen)
        .animation(.easeOut(duration: 0.12), value: viewModel.isPreviewOpen)
    }

    // MARK: - Search bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            if !viewModel.isAtRoot {
                Button {
                    viewModel.pop()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Back (Esc)")
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26)
            }

            SearchField(text: $viewModel.query, placeholder: viewModel.currentScreen.searchPlaceholder)
                .frame(height: 30)

            if viewModel.currentScreen.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
            if !viewModel.isAtRoot {
                Text(viewModel.currentScreen.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 58)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let text = viewModel.currentScreen.fullText {
            ScrollView {
                Text(text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        } else if viewModel.sections.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("No Results")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        } else if case .grid(let columns) = viewModel.currentScreen.layout {
            ResultGridView(viewModel: viewModel, columns: columns)
        } else if viewModel.currentScreen.showsDetailPane {
            HStack(spacing: 0) {
                ResultListView(viewModel: viewModel)
                    .frame(width: 300)
                Divider().opacity(0.6)
                DetailPaneView(item: viewModel.selectedItem)
            }
        } else {
            ResultListView(viewModel: viewModel)
        }
    }
}

// MARK: - Result list

struct ResultListView: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        let selectedRowID = viewModel.selectedItem?.id
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.top, 10)
                                .padding(.bottom, 4)
                        }
                        ForEach(section.items) { item in
                            ResultRow(item: item,
                                      isSelected: item.id == selectedRowID,
                                      compact: viewModel.currentScreen.showsDetailPane)
                                .id(item.id)
                                .contentShape(Rectangle())
                                .onDrag { FileDrag.provider(item.filePath) }
                                .onContinuousHover { phase in
                                    if case .active = phase { viewModel.hover(item) }
                                }
                                // A single tap gesture: pairing it with a double-tap one made every
                                // click wait out the double-click interval.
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
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: viewModel.selectedID) { _, id in
                // Only keyboard moves scroll; a row picked with the mouse is already in view.
                guard let id, !viewModel.consumeMouseSelection() else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

// MARK: - Result grid

struct ResultGridView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let columns: Int

    var body: some View {
        let selectedTileID = viewModel.selectedItem?.id
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.sections) { section in
                        if let title = section.title {
                            HStack(alignment: .firstTextBaseline) {
                                Text(title)
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(section.items.count)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 6)
                            .padding(.top, 12)
                            .padding(.bottom, 6)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns),
                                  alignment: .leading, spacing: 10) {
                            ForEach(section.items) { item in
                                GridTile(item: item, isSelected: item.id == selectedTileID) { action in
                                    viewModel.select(item)
                                    viewModel.perform(action, on: item)
                                }
                                    .id(item.id)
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
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .onChange(of: viewModel.selectedID) { _, id in
                guard let id, !viewModel.consumeMouseSelection() else { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
            }
        }
    }
}

/// Drags an item's file out of the launcher (into Claude Code, Finder, Messages…).
enum FileDrag {
    static func provider(_ path: String?) -> NSItemProvider {
        guard let path, FileManager.default.fileExists(atPath: path) else { return NSItemProvider() }
        let url = URL(fileURLWithPath: path)
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        provider.suggestedName = url.lastPathComponent
        return provider
    }
}

/// A grid tile: the item's preview filling the tile, an optional badge, quick buttons on hover,
/// then its title and subtitle.
struct GridTile: View {
    let item: ResultItem
    let isSelected: Bool
    var onAction: (ItemAction) -> Void = { _ in }
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.28))
                if let path = item.filePath {
                    FilePreviewView(path: path, size: 480, cornerRadius: 0)
                } else {
                    IconView(icon: item.icon, size: 48)
                }
            }
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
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
            .padding(.horizontal, 3)
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .onHover { inside in withAnimation(.easeOut(duration: 0.1)) { hovering = inside } }
    }
}

/// Space / ⌘Y: the selected file nearly full size over the launcher. Arrow keys keep moving
/// the selection underneath, so you can flip through captures.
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

struct ResultRow: View {
    let item: ResultItem
    let isSelected: Bool
    var compact = false

    var body: some View {
        switch item.style {
        case let .calculation(expression, expressionCaption, resultCaption) where !compact:
            CalculationCard(expression: expression, result: item.title,
                            expressionCaption: expressionCaption, resultCaption: resultCaption,
                            isSelected: isSelected)
        case let .metric(value, caption, symbol, color) where !compact:
            MetricCard(value: value, caption: caption, title: item.title, subtitle: item.subtitle,
                       symbol: symbol, color: color, isSelected: isSelected)
        default:
            standardRow
        }
    }

    private var standardRow: some View {
        HStack(spacing: 10) {
            IconView(icon: item.icon, size: 22)
            Text(item.title)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .layoutPriority(1)
            if let subtitle = item.subtitle, !compact {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let accessory = item.accessory {
                Text(accessory)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
        )
    }
}

/// The calculator result: expression → answer, big enough to spot at a glance.
struct CalculationCard: View {
    let expression: String
    let result: String
    let expressionCaption: String
    let resultCaption: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 0) {
            side(text: expression, caption: expressionCaption, weight: .regular, primary: false)
            Image(systemName: "arrow.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44)
            side(text: result, caption: resultCaption, weight: .semibold, primary: true)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 104)
        .background(cardBackground)
        .overlay(cardBorder)
        .padding(.vertical, 2)
    }

    private func side(text: String, caption: String, weight: Font.Weight, primary: Bool) -> some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.system(size: 30, weight: weight, design: .rounded))
                .foregroundStyle(primary ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .textSelection(.enabled)
            Text(caption)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }

    private var cardBackground: some View {
        let fill: Color = isSelected ? Color.orange.opacity(0.16) : Color.primary.opacity(0.05)
        return RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill)
    }

    private var cardBorder: some View {
        let stroke: Color = isSelected ? Color.orange.opacity(0.55) : Color.primary.opacity(0.08)
        return RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(stroke, lineWidth: 1)
    }
}

/// One headline number from a module (System Monitor's CPU, battery…).
struct MetricCard: View {
    let value: String
    let caption: String
    let title: String
    let subtitle: String?
    let symbol: String
    let color: Color
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 16) {
            IconView(icon: .symbol(symbol, color), size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 4) {
                Text(value)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? color.opacity(0.16) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? color.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(.vertical, 2)
    }
}

struct IconView: View {
    let icon: ItemIcon
    var size: CGFloat = 22

    var body: some View {
        switch icon {
        case .file(let path):
            Image(nsImage: IconCache.icon(forPath: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .symbol(let name, let color):
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(color.gradient)
                Image(systemName: name)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: size, height: size)
        case .text(let text):
            Text(text)
                .font(.system(size: size * 0.82))
                .frame(width: size, height: size)
        case .preview(let path):
            FilePreviewView(path: path, size: size, cornerRadius: size * 0.18)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Detail pane

struct DetailPaneView: View {
    let item: ResultItem?

    var body: some View {
        if let detail = item?.detail {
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

// MARK: - Action panel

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

struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
    }
}

// MARK: - Footer

struct FooterView: View {
    @ObservedObject var viewModel: LauncherViewModel

    var body: some View {
        HStack(spacing: 10) {
            if let toast = viewModel.toast {
                Image(systemName: toastSymbol(toast.style))
                    .foregroundColor(toastColor(toast.style))
                Text(toast.message)
                    .lineLimit(1)
            } else {
                Image(systemName: "command.square.fill")
                    .foregroundStyle(.secondary)
                Text(viewModel.isAtRoot ? "XCast" : viewModel.currentScreen.title)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if viewModel.selectedItem?.filePath != nil, !viewModel.isPreviewOpen {
                HStack(spacing: 6) {
                    Text("Quick Look").foregroundStyle(.secondary)
                    KeyCap(text: "Space")
                }
                Divider().frame(height: 16)
            }
            if let primary = viewModel.selectedActions.first {
                Button { viewModel.run(viewModel.selectedItem!, actionIndex: 0) } label: {
                    HStack(spacing: 6) {
                        Text(primary.title).foregroundStyle(.primary)
                        KeyCap(text: "↵")
                    }
                }
                .buttonStyle(.plain)
                Divider().frame(height: 16)
                Button { viewModel.toggleActionPanel() } label: {
                    HStack(spacing: 6) {
                        Text("Actions").foregroundColor(viewModel.isActionPanelOpen ? Color.primary : Color.secondary)
                        KeyCap(text: "⌘K")
                    }
                }
                .buttonStyle(.plain)
            }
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
