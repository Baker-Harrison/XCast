import Foundation

extension LauncherViewModel {
    func refreshLiveResults() {
        let ids = Set(items.compactMap { item -> String? in
            if case .metric = item.style { return item.id }
            return item.id.hasPrefix("highlight:") ? item.id : nil
        })
        guard !ids.isEmpty else { return }
        let fresh = environment.modules.liveItems(for: ids, query: query.trimmingCharacters(in: .whitespaces))
        guard fresh.count == ids.count else { refresh(); return }
        guard let next = Self.replacingLiveResults(in: sections, with: fresh) else { return }
        items = next.flatMap(\.items)
        sections = next
    }

    static func replacingLiveResults(in sections: [ResultSection], with fresh: [String: ResultItem]) -> [ResultSection]? {
        var changed = false
        let next = sections.map { section in
            var copy = section
            copy.items = section.items.map { item in
                guard let update = fresh[item.id] else { return item }
                if update.title == item.title && update.subtitle == item.subtitle && update.icon == item.icon
                    && update.accessory == item.accessory && update.badge == item.badge && update.style == item.style
                    && update.actions.map(\.title) == item.actions.map(\.title) {
                    return item
                }
                changed = true
                return update
            }
            return copy
        }
        return changed ? next : nil
    }
}
