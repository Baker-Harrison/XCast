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
        let catalog = AgentModelCatalog.builtIn
        var options = LaunchOptions(model: "opus", effort: .medium)
        let picker = ModelPickerView(options: Binding(get: { options }, set: { options = $0 }), catalog: catalog, preferences: preferences)
        try render(picker.background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 560, height: 390), name: "model-picker")

        let composer = ComposerView(draft: .constant(""), options: .constant(options), catalog: catalog, preferences: preferences,
                                    isWorking: false, focusRequest: 0, warning: nil, onSend: {}, onStop: {})
        try render(composer.padding(20).background(Color.black), size: NSSize(width: 760, height: 150), name: "composer")

        let deck = AgentDeck(store: store)
        deck.useFolder("/Users/me/Developer/XCast")
        try render(AgentDeckView(deck: deck).background(Color(white: 0.14)), size: AgentDeck.size, name: "deck-empty")
        let samples: [(String, AgentRunState, Bool)] = [
            ("Fix capture border inset on Retina", .waitingForYou, false), ("Add agent threads to launcher", .running, false),
            ("Speed up clipboard history search", .idle, true), ("Rename window snapping presets", .idle, false),
        ]
        for (title, state, unseen) in samples {
            let thread = store.startThread(in: "/Users/me/Developer/XCast", prompt: title, options: .standard)
            store.updateThread(thread.id) { thread in
                thread.state = state
                thread.lastMessage = "Updated CaptureChrome.swift and added a test for the Retina inset."
                thread.touchedFiles = ["/Users/me/Developer/XCast/Sources/XCastKit/CaptureChrome.swift"]
                if unseen { thread.finishedAt = Date(); thread.lastViewedAt = .distantPast }
            }
        }
        deck.goHome()
        try render(AgentDeckView(deck: deck).background(Color(white: 0.14)), size: AgentDeck.size, name: "deck-inbox")
        deck.prompt = "clipboard"
        try render(AgentDeckView(deck: deck).background(Color(white: 0.14)), size: AgentDeck.size, name: "deck-search")
        deck.prompt = ""
        deck.showFolders()
        try render(AgentDeckView(deck: deck).background(Color(white: 0.14)), size: AgentDeck.size, name: "deck-folders")
        if let first = store.threads.last { deck.open(first.id) }
        try render(AgentDeckView(deck: deck).background(Color(white: 0.14)), size: AgentDeck.size, name: "deck-thread")

        var transcript = Transcript()
        let now = Date()
        transcript.appendUser("The screenshot border looks wrong on Retina displays. Can you fix the inset?", at: now)
        transcript.apply(.assistantText(messageID: "a", text: "I'll look at how the capture chrome draws its border.\n\n```swift\nlet inset = 1 / scale\n```"), at: now)
        transcript.apply(.toolCall(id: "t1", name: "Read", input: .object(["file_path": .string("/Users/me/Developer/XCast/Sources/XCastKit/CaptureChrome.swift")])), at: now)
        transcript.apply(.toolResult(id: "t1", text: "ok", isError: false), at: now)
        transcript.apply(.toolCall(id: "t2", name: "Bash", input: .object(["command": .string("swift build")])), at: now)
        transcript.apply(.permission(PermissionRequest(requestID: "r", toolName: "Bash", displayName: "Bash", input: .object(["command": .string("make install")]),
                                                       summary: "make install", suggestions: .array([.null]), toolUseID: "t3")), at: now)
        let rows = VStack(alignment: .leading, spacing: 14) {
            ForEach(transcript.entries) { entry in
                switch entry.kind {
                case .user(let text): UserMessageRow(text: text)
                case .assistant(let text, _, let streaming): AssistantMessageRow(text: text, isStreaming: streaming)
                case .tool(let tool): ToolCallRow(tool: tool)
                case .permission(let request, let resolution): PermissionCard(request: request, resolution: resolution) { _ in }
                case .notice(let text, let isError): NoticeRow(text: text, isError: isError)
                case .finished(let outcome): TurnFooterRow(outcome: outcome)
                }
            }
            Spacer()
        }
        try render(rows.padding(24).background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 780, height: 560), name: "transcript")
    }
}
