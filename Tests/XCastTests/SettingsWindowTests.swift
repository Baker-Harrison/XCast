import AppKit
import SwiftUI
import Testing
@testable import XCast
import XCastKit

@MainActor
struct SettingsWindowTests {
    private func makeEnvironment(_ name: String) -> AppEnvironment {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-\(name)-\(UUID().uuidString)", isDirectory: true)
        return AppEnvironment(host: DetachedHost(),
                              preferences: .isolated(named: "xcast.test.\(name).\(UUID().uuidString)"),
                              supportDirectory: dir)
    }

    private static func firstSubview<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { firstSubview(of: type, in: $0) }.first
    }

    @Test func everySettingsTabKeepsSplitViewLockedToWindowBounds() async throws {
        let env = makeEnvironment("settings-all-tabs")
        let controller = SettingsWindowController(environment: env, frameAutosaveName: nil)
        controller.show(tab: .general, activate: false)
        defer { controller.close() }

        let window = try #require(controller.currentWindow)
        let moduleTabs = env.modules.modules.map { SettingsTab.module($0.id) }
        let allTabs: [SettingsTab] = [.general, .snippets, .quickLinks, .scripts] + moduleTabs + [.permissions, .about, .quickLinks, .general]

        for tab in allTabs {
            controller.show(tab: tab, activate: false)
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(40))
                window.contentView?.layoutSubtreeIfNeeded()
            }

            let content = try #require(window.contentView)
            let split = try #require(Self.firstSubview(of: NSSplitView.self, in: content))
            #expect(split.frame.height == 640, "tab \(tab) height \(split.frame.height)")
            #expect(split.frame.width == 920, "tab \(tab) width \(split.frame.width)")
            #expect(split.arrangedSubviews.count == 2, "tab \(tab)")

            let sidebar = split.arrangedSubviews[0]
            let detail = split.arrangedSubviews[1]
            #expect(sidebar.frame.height == 640, "sidebar height on \(tab)")
            #expect(sidebar.frame.width >= 200 && sidebar.frame.width <= 260, "sidebar width \(sidebar.frame.width) on \(tab)")
            #expect(detail.frame.height == 640, "detail height on \(tab)")
            #expect(detail.frame.width >= 600, "detail width \(detail.frame.width) on \(tab)")
            #expect(window.title == tab.windowTitle(modules: env.modules.modules), "window title on \(tab)")

            if tab == .general {
                let table = try #require(Self.firstSubview(of: NSTableView.self, in: sidebar))
                #expect(table.numberOfRows >= env.modules.modules.count + 6)
            }
        }
    }

    @Test func selectingSpecificSnippetAndQuickLinkUpdatesState() {
        let env = makeEnvironment("settings-selection")
        let controller = SettingsWindowController(environment: env, frameAutosaveName: nil)
        let snippet = env.snippets.add()
        let link = env.quickLinks.add()

        controller.show(tab: .snippets, selecting: snippet.id, activate: false)
        #expect(controller.currentState.tab == .snippets)
        #expect(controller.currentState.selectedSnippetID == snippet.id)

        controller.show(tab: .quickLinks, selecting: link.id, activate: false)
        #expect(controller.currentState.tab == .quickLinks)
        #expect(controller.currentState.selectedQuickLinkID == link.id)

        controller.close()
    }

    @Test func closingAndReopeningRebuildsHealthyWindow() async throws {
        let env = makeEnvironment("settings-reopen")
        let controller = SettingsWindowController(environment: env, frameAutosaveName: nil)
        controller.show(tab: .quickLinks, activate: false)
        #expect(controller.currentWindow != nil)

        controller.close()
        try await Task.sleep(for: .milliseconds(80))
        #expect(controller.currentWindow == nil)

        controller.show(tab: .permissions, activate: false)
        defer { controller.close() }
        let reopened = try #require(controller.currentWindow)
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(40))
            reopened.contentView?.layoutSubtreeIfNeeded()
        }
        let content = try #require(reopened.contentView)
        let split = try #require(Self.firstSubview(of: NSSplitView.self, in: content))
        #expect(split.frame.height == 640)
        #expect(reopened.title == "Permissions")
    }
}
