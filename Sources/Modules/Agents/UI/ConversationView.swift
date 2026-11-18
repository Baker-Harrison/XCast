import SwiftUI
import UniformTypeIdentifiers
import XCastKit

struct ConversationView: View {
    @ObservedObject var surface: AgentSurface

    private var store: AgentStore { surface.store }

    var body: some View {
        VStack(spacing: 0) {
            ConversationHeader(surface: surface)
            Divider().opacity(0.5)
            ZStack(alignment: .bottom) {
                if let id = surface.threadID, let session = store.session(for: id) {
                    TranscriptView(session: session).id(id)
                } else {
                    NewThreadPlaceholder(surface: surface)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 8) {
                if let id = surface.threadID, let session = store.session(for: id), let request = session.transcript.pendingPermissions.first {
                    PermissionBar(request: request) { session.answer(request, with: $0) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if !surface.suggestions.isEmpty {
                    SuggestionList(surface: surface)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                ComposerBox(surface: surface)
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
        }
        .onDrop(of: [.fileURL, .png, .tiff, .image], isTargeted: $surface.isDropTargeted) { providers in
            DropLoader.load(providers, into: store.attachmentsDirectory) { surface.addAttachments($0) }
            return true
        }
        .animation(.easeOut(duration: 0.18), value: surface.threadID)
    }
}

struct ConversationHeader: View {
    @ObservedObject var surface: AgentSurface

    var body: some View {
        HStack(spacing: 10) {
            if let thread = surface.thread {
                let attention = AttentionRanking.attention(of: thread, now: Date())
                VStack(alignment: .leading, spacing: 1) {
                    Text(thread.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(thread.folderName).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                status(thread, attention)
                Button { surface.store.setDone(thread.id, !thread.isDone) } label: {
                    Label(thread.isDone ? "Reopen" : "Mark done", systemImage: thread.isDone ? "arrow.uturn.left" : "checkmark")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().strokeBorder(AgentTheme.hairline))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("⌘D")
                ThreadMenu(surface: surface, thread: thread)
            } else {
                Text("New thread").font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 48)
    }

    @ViewBuilder
    private func status(_ thread: AgentThread, _ attention: Attention) -> some View {
        switch attention {
        case .working:
            HStack(spacing: 5) { SpinningMark(size: 11, isSpinning: true); Text("Working") }
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        case .needsYou:
            HStack(spacing: 5) { Circle().fill(thread.state == .failed ? Color.red : Color.orange).frame(width: 6, height: 6); Text(thread.state == .failed ? "Stopped" : "Needs you") }
                .font(.system(size: 11.5)).foregroundStyle(thread.state == .failed ? Color.red : Color.orange)
        default:
            EmptyView()
        }
    }
}

struct ThreadMenu: View {
    @ObservedObject var surface: AgentSurface
    let thread: AgentThread

    var body: some View {
        let store = surface.store
        Menu {
            Button(thread.isPinned ? "Unpin" : "Pin to top") { store.togglePinned(thread.id) }
            Button("New thread in \(thread.folderName)") { surface.startNew(in: thread.folder) }
            Button("Reveal folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: thread.folder)]) }
            Button("Copy session ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(thread.sessionID, forType: .string)
            }
            Divider()
            Button(thread.isArchived ? "Unarchive" : "Archive") { store.setArchived(thread.id, !thread.isArchived) }
            Button("Delete thread", role: .destructive) {
                surface.startNew(in: thread.folder)
                store.delete(thread.id)
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct NewThreadPlaceholder: View {
    @ObservedObject var surface: AgentSurface

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            ClaudeMark(size: 26)
            Text(surface.folder.map { "What should we do in \(URL(fileURLWithPath: $0).lastPathComponent)?" } ?? "Pick a folder to start")
                .font(.system(size: 16, weight: .semibold))
            Text("Type / for skills and commands, @ to mention files, or drop in screenshots and files.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            if let warning = availabilityWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange).padding(.top, 6)
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 40)
    }

    private var availabilityWarning: String? {
        switch surface.store.availability {
        case .notInstalled: "Claude Code isn't installed. Install it from claude.com/code, then try again."
        case .loggedOut: "Claude Code is signed out. Run claude in Terminal to sign in."
        case .ready, .checking: nil
        }
    }
}

enum DropLoader {
    static func load(_ providers: [NSItemProvider], into directory: URL, completion: @escaping @MainActor ([AgentAttachment]) -> Void) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let path = url?.path else { return }
                    MainThread.fromAnyThread { completion([AgentAttachment.forFile(path)]) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    MainThread.fromAnyThread {
                        guard let image = NSImage(data: data), let saved = AttachmentIO.save(image, in: directory) else { return }
                        completion([saved])
                    }
                }
            }
        }
    }
}
