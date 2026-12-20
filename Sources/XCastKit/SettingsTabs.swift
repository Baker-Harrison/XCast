import SwiftUI

public struct SettingsPane: Identifiable {
    public let id: String
    public let title: String
    private let build: () -> AnyView

    public init<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.id = title; self.title = title; self.build = { AnyView(content()) }
    }

    @MainActor func makeView() -> AnyView { build() }
}

public struct SettingsTabs: View {
    private let panes: [SettingsPane]
    @State private var selection: String
    @State private var hoveredID: String?
    @Namespace private var tabIndicator

    public init(_ panes: [SettingsPane]) {
        self.panes = panes
        _selection = State(initialValue: panes.first?.id ?? "")
    }

    public var body: some View {
        VStack(spacing: 0) {
            if panes.count > 1 {
                HStack(spacing: 2) {
                    ForEach(panes) { pane in
                        let selected = pane.id == selection, hovered = pane.id == hoveredID
                        Button { withAnimation(.snappy(duration: 0.18, extraBounce: 0)) { selection = pane.id } } label: {
                            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                            Text(pane.title)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.primary : (hovered ? Color.primary.opacity(0.85) : Color.secondary))
                                .padding(.horizontal, 11).padding(.vertical, 5)
                                .background {
                                    if selected {
                                        shape.fill(Color.primary.opacity(0.1))
                                            .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                                            .matchedGeometryEffect(id: "activeSettingsTab", in: tabIndicator)
                                    } else if hovered {
                                        shape.fill(Color.primary.opacity(0.05))
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hoveredID = $0 ? pane.id : (hoveredID == pane.id ? nil : hoveredID) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 7)
                Divider()
            }
            if let pane = panes.first(where: { $0.id == selection }) ?? panes.first {
                pane.makeView().id(pane.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .onChange(of: panes.map(\.id)) { _, ids in
            if !ids.contains(selection), let first = ids.first { selection = first }
        }
    }
}

public struct ModulePageHeader: View {
    let name: String
    let summary: String
    let symbol: String
    let color: Color
    @Binding var isEnabled: Bool

    public init(name: String, summary: String, symbol: String, color: Color, isEnabled: Binding<Bool>) {
        self.name = name; self.summary = summary; self.symbol = symbol; self.color = color; _isEnabled = isEnabled
    }

    public var body: some View {
        HStack(spacing: 12) {
            XCastIconBadge(symbol: symbol, color: color, size: 32).opacity(isEnabled ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 14.5, weight: .semibold))
                Text(summary).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            Text(isEnabled ? "On" : "Off").font(.system(size: 11, weight: .medium)).foregroundStyle(isEnabled ? Color.green : Color.secondary)
            Toggle("Enable \(name)", isOn: $isEnabled).toggleStyle(.switch).controlSize(.small).labelsHidden()
                .help(isEnabled ? "Turn \(name) off" : "Turn \(name) on")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .animation(.easeOut(duration: 0.15), value: isEnabled)
    }
}
