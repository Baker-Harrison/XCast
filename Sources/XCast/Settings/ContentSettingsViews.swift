import AppKit
import Combine
import ServiceManagement
import SwiftUI
import XCastCore
import XCastKit

struct SnippetSettingsView: View {
    @ObservedObject var store: SnippetStore
    @ObservedObject var settings: AppSettings
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Expand snippet keywords as I type (requires Accessibility)", isOn: $settings.snippetExpansionEnabled)

            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(store.snippets) { snippet in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snippet.name.isEmpty ? "Untitled" : snippet.name)
                                if !snippet.keyword.isEmpty {
                                    Text(snippet.keyword).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tag(snippet.id)
                        }
                    }
                    .listStyle(.bordered(alternatesRowBackgrounds: false))
                    ListButtons(add: {
                        selection = store.add().id
                    }, remove: {
                        guard let id = selection else { return }
                        selection = nil
                        store.delete(id: id)
                    }, canRemove: selection != nil)
                }
                .frame(width: 220)

                if let index = store.snippets.firstIndex(where: { $0.id == selection }) {
                    SnippetEditor(snippet: $store.snippets[index])
                } else {
                    EmptyEditor(text: "Select a snippet or press + to create one")
                }
            }
        }
        .onAppear {
            if selection == nil { selection = store.snippets.last?.id }
        }
    }
}

struct SnippetEditor: View {
    @Binding var snippet: Snippet

    var body: some View {
        Form {
            TextField("Name", text: $snippet.name)
            TextField("Keyword", text: $snippet.keyword, prompt: Text("e.g. ;sig"))
            VStack(alignment: .leading, spacing: 4) {
                Text("Text")
                TextEditor(text: $snippet.text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.15)))
            }
            Text("Placeholders: {date} {time} {datetime} {day} {date:yyyy-MM-dd} {clipboard} {uuid} {cursor}")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct QuickLinkSettingsView: View {
    @ObservedObject var store: QuickLinkStore
    @State private var selection: UUID?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.links) { link in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.name.isEmpty ? "Untitled" : link.name)
                            if !link.keyword.isEmpty {
                                Text(link.keyword).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tag(link.id)
                    }
                    .onMove { from, to in store.links.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: false))
                ListButtons(add: {
                    selection = store.add().id
                }, remove: {
                    guard let id = selection else { return }
                    selection = nil
                    store.delete(id: id)
                }, canRemove: selection != nil)
            }
            .frame(width: 220)

            if let index = store.links.firstIndex(where: { $0.id == selection }) {
                QuickLinkEditor(link: $store.links[index])
            } else {
                EmptyEditor(text: "Select a quick link or press + to create one")
            }
        }
        .onAppear {
            if selection == nil { selection = store.links.first?.id }
        }
    }
}

struct QuickLinkEditor: View {
    @Binding var link: QuickLink

    var body: some View {
        Form {
            TextField("Name", text: $link.name)
            TextField("Keyword", text: $link.keyword, prompt: Text("e.g. gh"))
            TextField("URL", text: $link.urlTemplate, prompt: Text("https://example.com/search?q={query}"))
            Text("Use {query} where the search text should go. Type “keyword text” in XCast to open it directly. File paths and app URL schemes work too.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ListButtons: View {
    let add: () -> Void
    let remove: () -> Void
    let canRemove: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 24, height: 20) }
            Button(action: remove) { Image(systemName: "minus").frame(width: 24, height: 20) }
                .disabled(!canRemove)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(4)
    }
}
