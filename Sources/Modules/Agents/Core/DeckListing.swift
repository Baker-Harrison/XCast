import Foundation

public enum DeckRow: Sendable, Equatable, Identifiable {
    case start(prompt: String)
    case label(String, count: Int?)
    case thread(AgentThread)
    case folder(FolderSuggestion)
    case showDone(count: Int)

    public var id: String {
        switch self {
        case .start: "start"
        case .label(let title, _): "label:\(title)"
        case .thread(let thread): "thread:\(thread.id)"
        case .folder(let folder): "folder:\(folder.path)"
        case .showDone: "show-done"
        }
    }

    public var isSelectable: Bool {
        if case .label = self { return false }
        return true
    }
}

public enum DeckListing {
    public static let quickSearchWordLimit = 3

    public static func homeRows(prompt: String, ordered: [(Attention, [AgentThread])], matches: [AgentThread],
                                showsDone: Bool) -> [DeckRow] {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else {
            var rows: [DeckRow] = [.start(prompt: trimmed)]
            let shown = matches.filter { !$0.isArchived }.prefix(8)
            if !shown.isEmpty {
                rows.append(.label("Matching threads", count: shown.count))
                rows += shown.map(DeckRow.thread)
            }
            return rows
        }
        var rows: [DeckRow] = []
        for (attention, threads) in ordered where attention != .archived {
            if attention == .done && !showsDone {
                rows.append(.showDone(count: threads.count))
                continue
            }
            rows.append(.label(attention.title, count: threads.count))
            rows += threads.map(DeckRow.thread)
        }
        return rows
    }

    public static func folderRows(_ suggestions: [FolderSuggestion]) -> [DeckRow] {
        var rows: [DeckRow] = []
        for (index, folder) in suggestions.enumerated() {
            if index == 0 || suggestions[index - 1].kind != folder.kind {
                rows.append(.label(title(for: folder.kind), count: nil))
            }
            rows.append(.folder(folder))
        }
        return rows
    }

    public static func title(for kind: FolderSuggestion.Kind) -> String {
        switch kind {
        case .recent: "Recent"
        case .repository: "Repositories"
        case .directory: "Folders"
        case .typed: "This folder"
        }
    }

    public static func defaultSelection(prompt: String, rows: [DeckRow]) -> Int? {
        let words = prompt.split(whereSeparator: \.isWhitespace).count
        if words > 0, words <= quickSearchWordLimit, let match = rows.firstIndex(where: { if case .thread = $0 { true } else { false } }) {
            return match
        }
        return rows.firstIndex(where: \.isSelectable)
    }

    public static func moved(_ selection: Int?, by offset: Int, in rows: [DeckRow]) -> Int? {
        let selectable = rows.indices.filter { rows[$0].isSelectable }
        guard !selectable.isEmpty else { return nil }
        guard let selection, let position = selectable.firstIndex(of: selection) else {
            return offset >= 0 ? selectable.first : selectable.last
        }
        return selectable[min(max(position + offset, 0), selectable.count - 1)]
    }
}
