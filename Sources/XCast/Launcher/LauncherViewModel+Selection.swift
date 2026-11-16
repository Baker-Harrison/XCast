import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import XCastCore
import XCastKit

@MainActor
extension LauncherViewModel {
    func select(_ item: ResultItem) {
        selectedID = item.id
    }

    func hover(_ item: ResultItem) {
        let location = NSEvent.mouseLocation
        defer { lastHoverLocation = location }
        guard let last = lastHoverLocation, last != location, !isActionPanelOpen, selectedID != item.id else { return }
        selectionByMouse = true
        selectedID = item.id
    }

    func click(_ item: ResultItem) {
        if isActionPanelOpen { closeActionPanel(); return }
        if selectedID != item.id {
            selectionByMouse = true
            selectedID = item.id
        }
        let now = ProcessInfo.processInfo.systemUptime
        if currentScreen.showsDetailPane || currentScreen.layout != .list {
            if let last = lastClick, last.id == item.id, now - last.time <= NSEvent.doubleClickInterval {
                lastClick = nil
                run(item)
            } else {
                lastClick = (item.id, now)
            }
        } else {
            run(item)
        }
        controller?.focusSearchField()
    }

    func hoverAction(_ index: Int) {
        let location = NSEvent.mouseLocation
        defer { lastHoverLocation = location }
        guard let last = lastHoverLocation, last != location else { return }
        actionPanelIndex = index
    }

    func consumeMouseSelection() -> Bool {
        defer { selectionByMouse = false }
        return selectionByMouse
    }

    func moveSelection(_ delta: Int) {
        selectionByMouse = false
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    func moveGridRow(_ delta: Int, columns: Int) {
        selectionByMouse = false
        guard !sections.isEmpty else { return }
        let s = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        let i = sections[s].items.firstIndex { $0.id == selectedID } ?? 0
        let column = i % columns
        let target = i + delta * columns
        if sections[s].items.indices.contains(target) {
            selectedID = sections[s].items[target].id
        } else if delta > 0, i / columns < (sections[s].items.count - 1) / columns {
            selectedID = sections[s].items.last?.id
        } else if delta > 0, s + 1 < sections.count {
            let next = sections[s + 1].items
            selectedID = next[min(column, next.count - 1)].id
        } else if delta < 0, s > 0 {
            let prev = sections[s - 1].items
            let lastRowStart = (prev.count - 1) / columns * columns
            selectedID = prev[min(lastRowStart + column, prev.count - 1)].id
        }
    }

    func moveSelectionToSection(_ delta: Int) {
        selectionByMouse = false
        guard !sections.isEmpty else { return }
        let current = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        let next = min(max(current + delta, 0), sections.count - 1)
        selectedID = sections[next].items.first?.id
    }
}
