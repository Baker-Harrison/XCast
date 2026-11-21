import AppKit
import Foundation
import SwiftUI
import Testing
import XCastCore
import XCastKit
@testable import AgentsKit

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["XCAST_SNAPSHOT_DIR"] != nil), .serialized)
struct ViewSnapshotRenderer {
    let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["XCAST_SNAPSHOT_DIR"] ?? NSTemporaryDirectory())

    func render<Content: View>(_ view: Content, size: NSSize, name: String, dark: Bool = true) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: output.appendingPathComponent("\(name).png"))
    }

    @Test func renderAgentViews() async throws {
        let directory = output.appendingPathComponent("store-\(UUID().uuidString)")
        let preferences = AgentPreferences(store: .isolated(named: "agents-snap-\(UUID().uuidString)"))
        preferences.notifies = false
        let store = AgentStore(files: JSONFileStore(directory: directory), preferences: preferences, locateClaude: { _ in nil })
        var options = LaunchOptions(model: "opus", effort: .high, ultracode: true)
        let menu = ModelMenu(options: Binding(get: { options }, set: { options = $0 }), catalog: .builtIn)
        try render(menu.background(Color(white: 0.16)), size: NSSize(width: 310, height: 520), name: "model-menu")
        try render(FolderMenu(store: store, current: nil) { _ in }.background(Color(white: 0.16)),
                   size: NSSize(width: 400, height: 340), name: "folder-menu")

        let surface = AgentSurface(store: store, host: DetachedHost())
        surface.chooseFolder("/Users/me/Developer/XCast")
        try render(ConversationView(surface: surface).background(Color(white: 0.14)), size: AgentSurface.size, name: "new-thread")

        store.updateCommands([
            SlashCommand(name: "review", summary: "Review the current changes (user)", argumentHint: ""),
            SlashCommand(name: "mattpocock-skills:code-review", summary: "(mattpocock-skills) Review changes since a fixed point", argumentHint: ""),
            SlashCommand(name: "compact", summary: "Free up context by summarizing the conversation so far", argumentHint: "<instructions>"),
        ], for: "/Users/me/Developer/XCast")
        surface.draft = ComposerDraft(text: "/rev", attachments: [AgentAttachment(kind: .file, path: "/tmp/notes.md")])
        surface.textChanged("/rev", cursor: 4)
        try render(ConversationView(surface: surface).background(Color(white: 0.14)), size: AgentSurface.size, name: "slash")
        surface.draft = ComposerDraft()
        surface.clearSuggestions()

        let thread = store.startThread(in: "/Users/me/Developer/XCast", prompt: "The screenshot border looks wrong on Retina displays. Can you fix the inset?", options: .standard)
        let session = try #require(store.session(for: thread.id))
        let now = Date()
        for event: AgentEvent in [
            .assistantText(messageID: "a", text: "I'll look at how the capture chrome draws its border."),
            .toolCall(id: "t1", name: "Read", input: .object(["file_path": .string("/x/CaptureChrome.swift")])),
            .toolResult(id: "t1", text: "ok", isError: false),
            .toolCall(id: "t2", name: "Grep", input: .object(["pattern": .string("inset")])),
            .toolResult(id: "t2", text: "ok", isError: false),
            .toolCall(id: "t3", name: "Edit", input: .object(["file_path": .string("/x/CaptureChrome.swift")])),
            .toolResult(id: "t3", text: "ok", isError: false),
            .assistantText(messageID: "b", text: "The border used a fixed **1pt** inset, which lands between pixels on Retina. I changed it to `1 / backingScale` so it stays crisp:\n\n```swift\nlet inset = 1 / window.backingScaleFactor\n```\n\nShall I run the tests?"),
            .permission(PermissionRequest(requestID: "r", toolName: "Bash", displayName: "Bash", input: .object(["command": .string("swift test --filter CaptureKitTests")]),
                                          summary: "swift test --filter CaptureKitTests", suggestions: .array([.null]), toolUseID: "t4")),
        ] { session.replay(event, at: now) }
        surface.open(thread.id)
        try render(ConversationView(surface: surface).background(Color(white: 0.14)), size: AgentSurface.size, name: "thread")
    }
}
