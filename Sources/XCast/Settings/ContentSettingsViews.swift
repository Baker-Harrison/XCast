import AppKit
import SwiftUI
import XCastCore
import XCastKit

struct SnippetSettingsView: View {
    @ObservedObject var store: SnippetStore
    @ObservedObject var settings: AppSettings
    let permissions: PermissionCenter
    let host: XCastHosting
    @ObservedObject var state: SettingsState

    private var missingAccessibility: Bool {
        settings.snippetExpansionEnabled && permissions.status(of: .accessibility) != .granted
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("Expand snippet keywords as I type", isOn: $settings.snippetExpansionEnabled)
                    .toggleStyle(.switch)
                Spacer(minLength: 8)
                if missingAccessibility {
                    Label("Needs Accessibility", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Permissions…") { host.openPermissions() }
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()

            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(selection: $state.selectedSnippetID) {
                        ForEach(store.snippets) { snippet in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snippet.name.isEmpty ? "Untitled" : snippet.name)
                                    .lineLimit(1)
                                if !snippet.keyword.isEmpty {
                                    Text(snippet.keyword)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 2)
                            .tag(snippet.id)
                        }
                    }
                    .listStyle(.inset)
                    Divider()
                    ListButtons(
                        count: store.snippets.count,
                        add: addSnippet,
                        remove: removeSelected,
                        canRemove: state.selectedSnippetID != nil
                    )
                }
                .frame(width: 220)

                Divider()

                if let selectedID = state.selectedSnippetID, let binding = snippetBinding(for: selectedID) {
                    SnippetEditor(snippet: binding)
                        .id(selectedID)
                } else {
                    EmptyEditor(
                        symbol: "text.quote",
                        title: store.snippets.isEmpty ? "No Snippets" : "No Snippet Selected",
                        subtitle: "Save reusable text with keywords and dynamic placeholders.",
                        actionTitle: "New Snippet",
                        action: addSnippet
                    )
                }
            }
        }
        .onAppear { ensureValidSelection() }
        .onChange(of: store.snippets.map(\.id)) { _, _ in ensureValidSelection() }
    }

    private func ensureValidSelection() {
        if let current = state.selectedSnippetID, store.snippets.contains(where: { $0.id == current }) {
            return
        }
        state.selectedSnippetID = store.snippets.first?.id
    }

    private func addSnippet() {
        state.selectedSnippetID = store.add().id
    }

    private func removeSelected() {
        guard let id = state.selectedSnippetID, let index = store.snippets.firstIndex(where: { $0.id == id }) else { return }
        if store.snippets.count > 1 {
            let nextIndex = index + 1 < store.snippets.count ? index + 1 : index - 1
            state.selectedSnippetID = store.snippets[nextIndex].id
        } else {
            state.selectedSnippetID = nil
        }
        store.delete(id: id)
    }

    private func snippetBinding(for id: UUID) -> Binding<Snippet>? {
        guard let initial = store.snippets.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { store.snippets.first(where: { $0.id == id }) ?? initial },
            set: { updated in
                guard let index = store.snippets.firstIndex(where: { $0.id == id }) else { return }
                store.snippets[index] = updated
            }
        )
    }
}

struct SnippetEditor: View {
    @Binding var snippet: Snippet

    private static let placeholders = ["{date}", "{time}", "{datetime}", "{day}", "{date:yyyy-MM-dd}", "{clipboard}", "{uuid}", "{cursor}"]

    var body: some View {
        Form {
            Section("Snippet") {
                TextField("Name", text: $snippet.name, prompt: Text("Snippet name"))
                TextField("Keyword", text: $snippet.keyword, prompt: Text("e.g. ;sig"))
            }
            Section {
                TextEditor(text: $snippet.text)
                    .font(.system(size: 13, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 160)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(Self.placeholders, id: \.self) { token in
                        Button {
                            snippet.text += token
                        } label: {
                            Text(token)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } header: {
                Text("Content")
            } footer: {
                Text("Click a placeholder to insert it. Placeholders expand when you paste or type the keyword.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct QuickLinkSettingsView: View {
    @ObservedObject var store: QuickLinkStore
    @ObservedObject var state: SettingsState

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $state.selectedQuickLinkID) {
                    ForEach(store.links) { link in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.name.isEmpty ? "Untitled" : link.name)
                                .lineLimit(1)
                            if !link.keyword.isEmpty {
                                Text(link.keyword)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(link.id)
                    }
                    .onMove { from, to in store.links.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.inset)
                Divider()
                ListButtons(
                    count: store.links.count,
                    add: addQuickLink,
                    remove: removeSelected,
                    canRemove: state.selectedQuickLinkID != nil
                )
            }
            .frame(width: 220)

            Divider()

            if let selectedID = state.selectedQuickLinkID, let binding = linkBinding(for: selectedID) {
                QuickLinkEditor(link: binding)
                    .id(selectedID)
            } else {
                EmptyEditor(
                    symbol: "link",
                    title: store.links.isEmpty ? "No Quick Links" : "No Quick Link Selected",
                    subtitle: "Open websites, searches, files or app URLs directly from XCast.",
                    actionTitle: "New Quick Link",
                    action: addQuickLink
                )
            }
        }
        .onAppear { ensureValidSelection() }
        .onChange(of: store.links.map(\.id)) { _, _ in ensureValidSelection() }
    }

    private func ensureValidSelection() {
        if let current = state.selectedQuickLinkID, store.links.contains(where: { $0.id == current }) {
            return
        }
        state.selectedQuickLinkID = store.links.first?.id
    }

    private func addQuickLink() {
        state.selectedQuickLinkID = store.add().id
    }

    private func removeSelected() {
        guard let id = state.selectedQuickLinkID, let index = store.links.firstIndex(where: { $0.id == id }) else { return }
        if store.links.count > 1 {
            let nextIndex = index + 1 < store.links.count ? index + 1 : index - 1
            state.selectedQuickLinkID = store.links[nextIndex].id
        } else {
            state.selectedQuickLinkID = nil
        }
        store.delete(id: id)
    }

    private func linkBinding(for id: UUID) -> Binding<QuickLink>? {
        guard let initial = store.links.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { store.links.first(where: { $0.id == id }) ?? initial },
            set: { updated in
                guard let index = store.links.firstIndex(where: { $0.id == id }) else { return }
                store.links[index] = updated
            }
        )
    }
}

struct QuickLinkEditor: View {
    @Binding var link: QuickLink

    private var previewURL: URL? {
        link.needsQuery ? link.url(for: "example") : link.url()
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $link.name, prompt: Text("Quick link name"))
                TextField("Keyword", text: $link.keyword, prompt: Text("e.g. gh"))
                TextField("URL", text: $link.urlTemplate, prompt: Text("https://example.com/search?q={query}"))
            } header: {
                Text("Quick Link")
            } footer: {
                Text("Use {query} where the search text should go. Type “keyword text” in XCast to open it directly. File paths and app URL schemes work too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !link.urlTemplate.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Preview") {
                    if let url = previewURL {
                        HStack(spacing: 10) {
                            Text(url.absoluteString)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button("Open") { NSWorkspace.shared.open(url) }
                                .controlSize(.small)
                        }
                    } else {
                        Label("Enter a valid URL or file path.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ListButtons: View {
    let count: Int
    let add: () -> Void
    let remove: () -> Void
    let canRemove: Bool

    var body: some View {
        HStack(spacing: 2) {
            Button(action: add) {
                Image(systemName: "plus")
                    .frame(width: 24, height: 22)
            }
            .help("Add")
            Button(action: remove) {
                Image(systemName: "minus")
                    .frame(width: 24, height: 22)
            }
            .disabled(!canRemove)
            .help("Remove")
            Spacer()
            Text("\(count)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .padding(.trailing, 8)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }
}
