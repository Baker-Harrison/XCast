import SwiftUI

struct ThreadPreview: View {
    @ObservedObject var store: AgentStore
    let threadID: String

    var body: some View {
        if let thread = store.thread(threadID) {
            let transcript = store.session(for: threadID)?.transcript
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(thread.title).font(.system(size: 14, weight: .semibold))
                    Text("\((thread.folder as NSString).abbreviatingWithTildeInPath) · \(store.catalog.displayName(for: thread.options.model)) \(thread.options.effort.title)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    if let activity = transcript?.activityLine, thread.state == .running || thread.state == .waitingForYou {
                        Label(activity, systemImage: "circle.dotted").font(.system(size: 12)).foregroundStyle(.green)
                    }
                    if let prompt = transcript?.userMessages.last {
                        Text(prompt).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(4)
                    }
                    Divider()
                    MarkdownText(text: String((transcript?.lastAssistantText ?? thread.lastMessage).suffix(1500)))
                    if !thread.touchedFiles.isEmpty {
                        Divider()
                        Text("Changed files").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        ForEach(thread.touchedFiles.prefix(8), id: \.self) { path in
                            Text(URL(fileURLWithPath: path).lastPathComponent).font(.system(size: 11.5, design: .monospaced))
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
