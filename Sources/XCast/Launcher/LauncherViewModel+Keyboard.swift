import AppKit
import Carbon.HIToolbox
import XCastKit

@MainActor
extension LauncherViewModel {
    func close() { controller?.hide() }
    func closeWithHUD(_ message: String, symbol: String = "checkmark.circle.fill") { close(); HUD.show(message, symbol: symbol) }
    func open(_ url: URL) { close(); NSWorkspace.shared.open(url) }
    func openSettings(_ tab: SettingsTab? = nil, selecting itemID: UUID? = nil) { close(); environment.openSettings(tab, itemID) }
    func copy(_ text: String, message: String = "Copied to Clipboard") { PasteService.copy(text); closeWithHUD(message) }
    func copy(_ image: NSImage) { PasteService.copy(image); closeWithHUD("Copied to Clipboard") }

    func showToast(_ message: String, style: Toast.Style = .success) {
        toastTask?.cancel(); toast = Toast(message: message, style: style)
        toastTask = MainThread.after(2.5) { [weak self] in self?.toast = nil }
    }

    func paste(_ text: String, cursorOffsetFromEnd: Int? = nil) {
        let target = previousApp; close()
        if !PasteService.paste(text, into: target, context: environment.context, cursorOffsetFromEnd: cursorOffsetFromEnd) {
            HUD.show("Could not paste. Check the target app and Accessibility access.", symbol: "exclamationmark.triangle.fill")
        }
    }

    func paste(_ image: NSImage) {
        let target = previousApp; close()
        if !PasteService.paste(image, into: target, context: environment.context) {
            HUD.show("Could not paste. Check the target app and Accessibility access.", symbol: "exclamationmark.triangle.fill")
        }
    }

    func select(_ item: ResultItem) { selectedID = item.id }
    func consumeMouseSelection() -> Bool { defer { selectionByMouse = false }; return selectionByMouse }

    func hover(_ item: ResultItem) {
        let loc = NSEvent.mouseLocation; defer { lastHoverLocation = loc }
        guard let last = lastHoverLocation, last != loc, !isActionPanelOpen, selectedID != item.id else { return }
        selectionByMouse = true; selectedID = item.id
    }

    func hoverAction(_ index: Int) {
        let loc = NSEvent.mouseLocation; defer { lastHoverLocation = loc }
        if let last = lastHoverLocation, last != loc { actionPanelIndex = index }
    }

    func click(_ item: ResultItem) {
        if isActionPanelOpen { closeActionPanel(); return }
        if selectedID != item.id { selectionByMouse = true; selectedID = item.id }
        let now = ProcessInfo.processInfo.systemUptime
        if currentScreen.showsDetailPane || currentScreen.layout != .list {
            if let last = lastClick, last.id == item.id, now - last.time <= NSEvent.doubleClickInterval { lastClick = nil; run(item) }
            else { lastClick = (item.id, now) }
        } else { run(item) }
        controller?.focusSearchField()
    }

    func moveSelection(_ delta: Int) {
        selectionByMouse = false; guard !items.isEmpty else { return }
        let cur = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(max(cur + delta, 0), items.count - 1)].id
    }

    func moveGridRow(_ delta: Int, columns: Int) {
        selectionByMouse = false; guard !sections.isEmpty else { return }
        let s = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        let i = sections[s].items.firstIndex { $0.id == selectedID } ?? 0
        let col = i % columns, target = i + delta * columns
        if sections[s].items.indices.contains(target) { selectedID = sections[s].items[target].id }
        else if delta > 0, i / columns < (sections[s].items.count - 1) / columns { selectedID = sections[s].items.last?.id }
        else if delta > 0, s + 1 < sections.count { let next = sections[s + 1].items; selectedID = next[min(col, next.count - 1)].id }
        else if delta < 0, s > 0 { let prev = sections[s - 1].items; selectedID = prev[min((prev.count - 1) / columns * columns + col, prev.count - 1)].id }
    }

    func moveSelectionToSection(_ delta: Int) {
        selectionByMouse = false; guard !sections.isEmpty else { return }
        let cur = sections.firstIndex { $0.items.contains { $0.id == selectedID } } ?? 0
        selectedID = sections[min(max(cur + delta, 0), sections.count - 1)].items.first?.id
    }

    func refreshLiveResults() {
        let ids = Set(items.compactMap { item -> String? in
            if case .metric = item.style { return item.id }
            return item.id.hasPrefix("highlight:") ? item.id : nil
        })
        guard !ids.isEmpty else { return }
        let fresh = environment.modules.liveItems(for: ids, query: query.trimmingCharacters(in: .whitespaces))
        guard fresh.count == ids.count else { refresh(); return }
        guard let next = Self.replacingLiveResults(in: sections, with: fresh) else { return }
        items = next.flatMap(\.items); sections = next
    }

    static func replacingLiveResults(in sections: [ResultSection], with fresh: [String: ResultItem]) -> [ResultSection]? {
        var changed = false
        let next = sections.map { section in
            var copy = section
            copy.items = section.items.map { item in
                guard let u = fresh[item.id] else { return item }
                if u.title == item.title && u.subtitle == item.subtitle && u.icon == item.icon && u.accessory == item.accessory
                    && u.badge == item.badge && u.style == item.style && u.actions.map(\.title) == item.actions.map(\.title) { return item }
                changed = true; return u
            }
            return copy
        }
        return changed ? next : nil
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyShortcut.relevantModifiers)
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if let editor = currentScreen.hostedEditor {
            if keyCode == kVK_Escape || (keyCode == kVK_ANSI_W && flags == .command) { exitEditor(); return true }
            if editor.isConfirmingDiscard {
                if (keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter) && flags.isEmpty { saveAndExitEditor(); return true }
                if keyCode == kVK_Delete && flags == .command { discardAndExitEditor(); return true }
                editor.keepEditing()
            }
            return editor.handleKey(event)
        }

        if let workspace = currentScreen.moduleWorkspace {
            if keyCode == kVK_Escape || (keyCode == kVK_ANSI_LeftBracket && flags == .command) { pop(); return true }
            if keyCode == kVK_ANSI_W && flags == .command { close(); return true }
            if keyCode == kVK_ANSI_Comma && flags == .command { openSettings(currentScreen.moduleID.map { .module($0) }); return true }
            return workspace.handleKey?(event) == true
        }

        if flags == .command, let digit = Int(chars), (1...9).contains(digit), digit <= dockWorkspaces.count {
            openWorkspace(dockWorkspaces[digit - 1].id); return true
        }
        if !isActionPanelOpen, selectedItem?.filePath != nil || isPreviewOpen {
            if (keyCode == kVK_Space && flags.isEmpty && query.isEmpty) || (keyCode == kVK_ANSI_Y && flags == .command) { togglePreview(); return true }
            if isPreviewOpen && keyCode == kVK_Escape { closePreview(); return true }
        }
        if (keyCode == kVK_ANSI_C && flags == .command && (controller?.searchFieldHasSelection ?? false))
            || (keyCode == kVK_Delete && flags == .command && !query.isEmpty) { return false }

        if isActionPanelOpen {
            switch keyCode {
            case kVK_DownArrow: actionPanelIndex = min(actionPanelIndex + 1, max(0, selectedActions.count - 1)); return true
            case kVK_UpArrow: actionPanelIndex = max(actionPanelIndex - 1, 0); return true
            case kVK_Return, kVK_ANSI_KeypadEnter: performActionPanelSelection(); return true
            case kVK_Escape: closeActionPanel(); return true
            case kVK_ANSI_K where flags == .command: closeActionPanel(); return true
            default: break
            }
        }

        if isPreviewOpen && flags.intersection([.command, .control, .option]).isEmpty {
            if keyCode == kVK_LeftArrow { moveSelection(-1); return true }
            if keyCode == kVK_RightArrow { moveSelection(1); return true }
        }
        if case .grid(let cols) = currentScreen.layout, flags.intersection([.command, .control, .option]).isEmpty {
            switch keyCode {
            case kVK_LeftArrow where query.isEmpty: moveSelection(-1); return true
            case kVK_RightArrow where query.isEmpty: moveSelection(1); return true
            case kVK_DownArrow: moveGridRow(1, columns: cols); return true
            case kVK_UpArrow: moveGridRow(-1, columns: cols); return true
            default: break
            }
        }

        switch keyCode {
        case kVK_DownArrow: flags.contains(.option) ? moveSelectionToSection(1) : moveSelection(1); return true
        case kVK_UpArrow: flags.contains(.option) ? moveSelectionToSection(-1) : moveSelection(-1); return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = selectedItem else { return true }
            if flags.isEmpty { run(item, actionIndex: 0) }
            else if flags == .command { run(item, actionIndex: 1) }
            else if let a = item.actions.first(where: { $0.shortcut?.matches(event) == true }) { perform(a, on: item) }
            return true
        case kVK_Escape:
            if !query.isEmpty { query = "" } else if !isAtRoot { pop() } else { close() }; return true
        case kVK_ANSI_K where flags == .command: toggleActionPanel(); return true
        case kVK_ANSI_Comma where flags == .command: openSettings(currentScreen.moduleID.map { .module($0) }); return true
        case kVK_ANSI_W where flags == .command: close(); return true
        case kVK_Delete where flags.isEmpty && query.isEmpty && !isAtRoot: pop(); return true
        case kVK_ANSI_LeftBracket where flags == .command: pop(); return true
        default: break
        }

        if flags == .control {
            if chars == "n" || chars == "j" { moveSelection(1); return true }
            if chars == "p" { moveSelection(-1); return true }
        }
        if !flags.isEmpty, let item = selectedItem, let a = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
            perform(a, on: item); return true
        }
        return false
    }
}
