import AppKit
import SwiftUI
import Testing
@testable import SwitcherKit
import XCastKit

@MainActor
struct SettingsLayoutTests {
    final class Selection: ObservableObject { @Published var page: Int? = 0 }

    enum Pane: String, CaseIterable { case whole, controls, appearance, exceptions, general }

    struct SettingsWindowContent: View {
        @ObservedObject var selection: Selection
        let pane: Pane

        var body: some View {
            NavigationSplitView {
                List(selection: $selection.page) {
                    ForEach(0..<14, id: \.self) { Text("Page \($0)").tag($0) }
                }
            } detail: {
                Group {
                    if selection.page == 1 {
                        VStack(spacing: 0) {
                            ModulePageHeader(name: "Window Switcher",
                                             summary: "Switch between every window across Spaces with ⌥⇥, with thumbnails, or by typing its title in the launcher.",
                                             symbol: "macwindow.on.rectangle", color: .indigo, isEnabled: .constant(true))
                            Divider()
                            paneView.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                    } else {
                        Form { Text("Short page") }.formStyle(.grouped)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }

        var paneView: AnyView {
            switch pane {
            case .whole: AnyView(SwitcherSettingsView())
            case .controls: AnyView(ControlsTab())
            case .appearance: AnyView(AppearanceTab())
            case .exceptions: AnyView(ExceptionsTab())
            case .general: AnyView(GeneralTab())
            }
        }
    }

    static func splitView(in view: NSView) -> NSView? {
        if view is NSSplitView { return view }
        return view.subviews.lazy.compactMap { splitView(in: $0) }.first
    }

    @Test(arguments: Pane.allCases) func switcherPageStaysInsideTheWindow(pane: Pane) async throws {
        let selection = Selection()
        let hosting = NSHostingController(rootView: SettingsWindowContent(selection: selection, pane: pane))
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 900, height: 620))
        window.orderBack(nil)
        defer { window.close() }

        for page in [0, 1, 0, 1] {
            selection.page = page
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(50))
                window.contentView?.layoutSubtreeIfNeeded()
            }
            let content = try #require(window.contentView)
            let split = try #require(Self.splitView(in: content))
            #expect(split.frame.height == 620, "\(pane) page \(page)")
        }
    }
}
