import AppKit
import SwiftUI
import XCastCore
import XCastKit

private struct MasterDetailSettingsView<Item: Identifiable, Editor: View>: View where Item.ID == UUID {
    let items: [Item]
    @Binding var selection: UUID?
    let name: (Item) -> String
    let keyword: (Item) -> String
    let emptySymbol: String
    let emptyNoun: String
    let onAdd: () -> UUID
    let onDelete: (UUID) -> Void
    let onUpdate: (Int, Item) -> Void
    var onMove: ((IndexSet, Int) -> Void)? = nil
    @ViewBuilder let editor: (Binding<Item>) -> Editor

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(items) { item in
                        let itemName = name(item), itemKeyword = keyword(item)
                        HStack(spacing: 6) {
                            Text(itemName.isEmpty ? "Untitled" : itemName).font(.system(size: 12.5)).lineLimit(1)
                            Spacer(minLength: 4)
                            if !itemKeyword.isEmpty {
                                Text(itemKeyword).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2).tag(item.id)
                    }
                    .onMove(perform: onMove)
                }
                .listStyle(.inset)
                Divider()
                ListButtons(count: items.count, add: addItem, remove: removeSelected, canRemove: selection != nil)
            }
            .frame(width: 215)
            Divider()
            if let selectedID = selection, let binding = itemBinding(for: selectedID) {
                editor(binding).id(selectedID)
            } else {
                EmptyEditor(symbol: emptySymbol, title: items.isEmpty ? "No \(emptyNoun)s" : "No Selection",
                            actionTitle: "New \(emptyNoun)", action: addItem)
            }
        }
        .onAppear { ensureValidSelection() }
        .onChange(of: items.map(\.id)) { _, _ in ensureValidSelection() }
    }

    private func ensureValidSelection() {
        if let current = selection, items.contains(where: { $0.id == current }) { return }
        selection = items.first?.id
    }

    private func addItem() { selection = onAdd() }

    private func removeSelected() {
        guard let id = selection, let index = items.firstIndex(where: { $0.id == id }) else { return }
        selection = items.count > 1 ? items[index + 1 < items.count ? index + 1 : index - 1].id : nil
        onDelete(id)
    }

    private func itemBinding(for id: UUID) -> Binding<Item>? {
        guard let initial = items.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { items.first(where: { $0.id == id }) ?? initial },
            set: { if let index = items.firstIndex(where: { $0.id == id }) { onUpdate(index, $0) } }
        )
    }
}

struct SnippetSettingsView: View {
    @ObservedObject var store: SnippetStore
    @ObservedObject var settings: AppSettings
    let permissions: PermissionCenter
    let host: XCastHosting
    @ObservedObject var state: SettingsState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("Auto-expand keywords", isOn: $settings.snippetExpansionEnabled).toggleStyle(.switch).controlSize(.small)
                Spacer(minLength: 8)
                if settings.snippetExpansionEnabled && permissions.status(of: .accessibility) != .granted {
                    Label("Needs Accessibility", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.orange)
                    Button("Permissions…") { host.openPermissions() }.controlSize(.small)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            MasterDetailSettingsView(
                items: store.snippets, selection: $state.selectedSnippetID, name: \.name, keyword: \.keyword,
                emptySymbol: "text.quote", emptyNoun: "Snippet", onAdd: { store.add().id },
                onDelete: { store.delete(id: $0) }, onUpdate: { store.snippets[$0] = $1 }
            ) { SnippetEditor(snippet: $0) }
        }
    }
}

struct SnippetEditor: View {
    @Binding var snippet: Snippet
    private static let placeholders = ["{date}", "{time}", "{datetime}", "{day}", "{date:yyyy-MM-dd}", "{clipboard}", "{uuid}", "{cursor}"]

    var body: some View {
        Form {
            Section("Snippet") {
                TextField("Name", text: $snippet.name, prompt: Text("Snippet name"))
                TextField("Keyword", text: $snippet.keyword, prompt: Text(";sig"))
            }
            Section("Content") {
                let box = RoundedRectangle(cornerRadius: 6, style: .continuous)
                TextEditor(text: $snippet.text)
                    .font(.system(size: 13, design: .monospaced)).scrollContentBackground(.hidden)
                    .padding(8).frame(minHeight: 160)
                    .background(box.fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(box.stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(Self.placeholders, id: \.self) { token in
                        Button { snippet.text += token } label: {
                            Text(token).font(.system(size: 11, design: .monospaced)).lineLimit(1).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct QuickLinkSettingsView: View {
    @ObservedObject var store: QuickLinkStore
    @ObservedObject var state: SettingsState

    var body: some View {
        MasterDetailSettingsView(
            items: store.links, selection: $state.selectedQuickLinkID, name: \.name, keyword: \.keyword,
            emptySymbol: "link", emptyNoun: "Quick Link", onAdd: { store.add().id },
            onDelete: { store.delete(id: $0) }, onUpdate: { store.links[$0] = $1 },
            onMove: { store.links.move(fromOffsets: $0, toOffset: $1) }
        ) { QuickLinkEditor(link: $0) }
    }
}

struct QuickLinkEditor: View {
    @Binding var link: QuickLink

    var body: some View {
        Form {
            Section("Quick Link") {
                TextField("Name", text: $link.name, prompt: Text("Quick link name"))
                TextField("Keyword", text: $link.keyword, prompt: Text("gh"))
                TextField("URL", text: $link.urlTemplate, prompt: Text("https://example.com/search?q={query}"))
            }
            if !link.urlTemplate.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Preview") {
                    if let url = link.needsQuery ? link.url(for: "example") : link.url() {
                        HStack(spacing: 10) {
                            Text(url.absoluteString).font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button("Open") { NSWorkspace.shared.open(url) }.controlSize(.small)
                        }
                    } else {
                        Label("Invalid URL or file path", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
        }
        .formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ListButtons: View {
    let count: Int; let add: () -> Void; let remove: () -> Void; let canRemove: Bool

    var body: some View {
        HStack(spacing: 2) {
            Button(action: add) { Image(systemName: "plus").frame(width: 24, height: 22) }.help("Add")
            Button(action: remove) { Image(systemName: "minus").frame(width: 24, height: 22) }.disabled(!canRemove).help("Remove")
            Spacer()
            Text("\(count)").font(.caption).foregroundStyle(.tertiary).monospacedDigit().padding(.trailing, 8)
        }
        .buttonStyle(.borderless).padding(.horizontal, 6).padding(.vertical, 4)
    }
}
