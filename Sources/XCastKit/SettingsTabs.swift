import SwiftUI

public struct SettingsPane: Identifiable {
    public let id: String
    public let title: String
    private let build: () -> AnyView

    public init<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.id = title
        self.title = title
        self.build = { AnyView(content()) }
    }

    @MainActor
    func makeView() -> AnyView {
        build()
    }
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
                        let selected = pane.id == selection
                        let hovered = pane.id == hoveredID
                        Button {
                            withAnimation(.snappy(duration: 0.18, extraBounce: 0)) {
                                selection = pane.id
                            }
                        } label: {
                            Text(pane.title)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.primary : (hovered ? Color.primary.opacity(0.85) : Color.secondary))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.primary.opacity(0.1))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                                            )
                                            .matchedGeometryEffect(id: "activeSettingsTab", in: tabIndicator)
                                    } else if hovered {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.primary.opacity(0.05))
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            hoveredID = inside ? pane.id : (hoveredID == pane.id ? nil : hoveredID)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                Divider()
            }
            if let pane = panes.first(where: { $0.id == selection }) ?? panes.first {
                pane.makeView()
                    .id(pane.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .onChange(of: panes.map(\.id)) { _, ids in
            if !ids.contains(selection), let first = ids.first {
                selection = first
            }
        }
    }
}
