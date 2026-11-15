import SwiftUI

/// One pane of a module's settings page.
public struct SettingsPane: Identifiable {
    public let id: String
    public let title: String
    public let content: AnyView

    public init<Content: View>(_ title: String, @ViewBuilder content: () -> Content) {
        self.id = title
        self.title = title
        self.content = AnyView(content())
    }
}

/// For module settings with several panes: a segmented control above the
/// selected pane, so every module page in XCast Settings looks the same.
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
                Picker("", selection: $selection) {
                    ForEach(panes) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.top, 4)
                .padding(.bottom, 2)
            }
            if let pane = panes.first(where: { $0.id == selection }) ?? panes.first {
                pane.content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}
