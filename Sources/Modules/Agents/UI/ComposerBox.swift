import SwiftUI

struct ComposerBox: View {
    @ObservedObject var surface: AgentSurface
    @State private var height: CGFloat = 22

    private var store: AgentStore { surface.store }
    private var isWorking: Bool { surface.threadID.flatMap { store.session(for: $0)?.isTurnActive } ?? false }

    var body: some View {
        let draft = surface.draft
        VStack(alignment: .leading, spacing: 10) {
            if !draft.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(draft.attachments) { attachment in
                            AttachmentChip(attachment: attachment) { surface.removeAttachment(attachment) }
                        }
                    }
                }
            }
            ZStack(alignment: .topLeading) {
                if draft.text.isEmpty {
                    Text(placeholder).font(.system(size: 14)).foregroundStyle(.tertiary).allowsHitTesting(false)
                }
                ComposerTextView(text: draft.text, height: $height, focusRequest: surface.focusRequest,
                                 cursorRequest: surface.cursorRequest,
                                 onChange: { surface.textChanged($0, cursor: $1) },
                                 onSubmit: { surface.send() },
                                 onAttachments: { pasteboard in
                                     let found = AttachmentIO.attachments(from: pasteboard, savingInto: store.attachmentsDirectory)
                                     surface.addAttachments(found)
                                     return !found.isEmpty
                                 })
                    .frame(height: height)
            }
            HStack(spacing: 4) {
                if surface.threadID == nil {
                    ChipButton(isActive: surface.isFolderMenuOpen, action: { surface.isFolderMenuOpen.toggle() }) {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        Text(surface.folder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Choose folder")
                    }
                    .help("Choose folder (⌘O)")
                    .popover(isPresented: $surface.isFolderMenuOpen, arrowEdge: .top) {
                        FolderMenu(store: store, current: surface.folder) { surface.chooseFolder($0) }
                    }
                }
                ChipButton(isActive: surface.isModelMenuOpen, action: { surface.isModelMenuOpen.toggle() }) {
                    ClaudeMark(size: 12)
                    Text(store.catalog.displayName(for: surface.options.model))
                    Text(surface.options.effort.title).foregroundStyle(.secondary)
                    if surface.options.ultracode { Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(AgentTheme.accent) }
                    if surface.options.speed == .fast { Image(systemName: "bolt.fill").foregroundStyle(.yellow) }
                    if surface.options.permissionMode != .auto { Image(systemName: surface.options.permissionMode.symbol).foregroundStyle(.secondary) }
                }
                .help("Model and settings (⇧⌘M)")
                .popover(isPresented: $surface.isModelMenuOpen, arrowEdge: .top) {
                    ModelMenu(options: Binding(get: { surface.options }, set: { surface.options = $0 }), catalog: store.catalog)
                }
                Spacer()
                sendButton(canSend: !draft.isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.055)))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(surface.isDropTargeted ? AgentTheme.accent : AgentTheme.hairline,
                              style: StrokeStyle(lineWidth: surface.isDropTargeted ? 1.5 : 1, dash: surface.isDropTargeted ? [5, 4] : []))
        )
    }

    private var placeholder: String {
        if isWorking { return "Add to the conversation — Claude reads it next" }
        return surface.threadID == nil ? "Ask Claude to build, fix or explain…" : "Reply…"
    }

    private func sendButton(canSend: Bool) -> some View {
        let stops = isWorking && !canSend
        return Button {
            if stops { surface.threadID.flatMap { store.session(for: $0) }?.interrupt() } else { surface.send() }
        } label: {
            Image(systemName: stops ? "stop.fill" : "arrow.up")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(canSend || stops ? Color.white : Color.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(canSend || stops ? AgentTheme.accent : AgentTheme.subtle))
        }
        .buttonStyle(.plain)
        .disabled(!canSend && !stops)
        .help(stops ? "Stop (⌘.)" : "Send (↵)")
        .accessibilityLabel(stops ? "Stop" : "Send")
    }
}
