import AppKit
import SwiftUI
import Testing
@testable import XCast

@MainActor
struct ScriptSettingsLayoutTests {
    final class Selection: ObservableObject { @Published var page: Int? = 0 }

    struct SettingsWindowContent: View {
        @ObservedObject var selection: Selection
        let settings: AppSettings
        let scripts: ScriptCommandStore

        var body: some View {
            NavigationSplitView {
                List(selection: $selection.page) {
                    ForEach(0..<14, id: \.self) { Text("Page \($0)").tag($0) }
                }
            } detail: {
                Group {
                    if selection.page == 1 {
                        ScriptSettingsView(settings: settings, scripts: scripts).padding(20)
                    } else {
                        Form { Text("Short page") }.formStyle(.grouped)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    static func splitView(in view: NSView) -> NSView? {
        if view is NSSplitView { return view }
        return view.subviews.lazy.compactMap { splitView(in: $0) }.first
    }

    @Test func scriptsPageStaysInsideTheWindow() async throws {
        let selection = Selection()
        let settings = AppSettings()
        let hosting = NSHostingController(rootView: SettingsWindowContent(selection: selection, settings: settings,
                                                                          scripts: ScriptCommandStore(settings: settings)))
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
            #expect(split.frame.height == 620, "page \(page)")
        }
    }
}
