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

    public init(_ panes: [SettingsPane]) {
        self.panes = panes
        _selection = State(initialValue: panes.first?.id ?? "")
    }

    public var body: some View {
        VStack(spacing: 0) {
            if panes.count > 1 {
                HStack {
                    Spacer(minLength: 0)
                    Picker("", selection: $selection) {
                        ForEach(panes) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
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
