import AppKit
import Carbon.HIToolbox
import XCastKit

@MainActor
extension LauncherViewModel {
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyShortcut.relevantModifiers)
        let keyCode = Int(event.keyCode)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if let editor = currentScreen.hostedEditor {
            if keyCode == kVK_Escape { exitEditor(); return true }
            if keyCode == kVK_ANSI_W && flags == .command { exitEditor(); return true }
            if editor.isConfirmingDiscard {
                if (keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter) && flags.isEmpty {
                    saveAndExitEditor()
                    return true
                }
                if keyCode == kVK_Delete && flags == .command {
                    discardAndExitEditor()
                    return true
                }
                editor.keepEditing()
            }
            return editor.handleKey(event)
        }

        if let workspace = currentScreen.moduleWorkspace {
            if keyCode == kVK_Escape { pop(); return true }
            if keyCode == kVK_ANSI_LeftBracket && flags == .command { pop(); return true }
            if keyCode == kVK_ANSI_W && flags == .command { close(); return true }
            if keyCode == kVK_ANSI_Comma && flags == .command {
                openSettings(currentScreen.moduleID.map { .module($0) })
                return true
            }
            if workspace.handleKey?(event) == true { return true }
            return false
        }

        if flags == .command, let digit = Int(chars), (1...9).contains(digit) {
            let dock = dockWorkspaces
            if digit <= dock.count {
                openWorkspace(dock[digit - 1].id)
                return true
            }
        }

        if !isActionPanelOpen, selectedItem?.filePath != nil || isPreviewOpen {
            if (keyCode == kVK_Space && flags.isEmpty && query.isEmpty) || (keyCode == kVK_ANSI_Y && flags == .command) {
                togglePreview()
                return true
            }
            if isPreviewOpen && keyCode == kVK_Escape {
                closePreview()
                return true
            }
        }
        if keyCode == kVK_ANSI_C && flags == .command && (controller?.searchFieldHasSelection ?? false) {
            return false
        }
        if keyCode == kVK_Delete && flags == .command && !query.isEmpty {
            return false
        }

        if isActionPanelOpen {
            switch keyCode {
            case kVK_DownArrow:
                actionPanelIndex = min(actionPanelIndex + 1, max(0, selectedActions.count - 1)); return true
            case kVK_UpArrow:
                actionPanelIndex = max(actionPanelIndex - 1, 0); return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                performActionPanelSelection(); return true
            case kVK_Escape:
                closeActionPanel(); return true
            case kVK_ANSI_K where flags == .command:
                closeActionPanel(); return true
            default:
                break
            }
        }

        if case .grid(let columns) = currentScreen.layout, flags.intersection([.command, .control, .option]).isEmpty {
            switch keyCode {
            case kVK_LeftArrow: moveSelection(-1); return true
            case kVK_RightArrow: moveSelection(1); return true
            case kVK_DownArrow: moveGridRow(1, columns: columns); return true
            case kVK_UpArrow: moveGridRow(-1, columns: columns); return true
            default: break
            }
        }

        switch keyCode {
        case kVK_DownArrow:
            if flags.contains(.option) { moveSelectionToSection(1) } else { moveSelection(1) }
            return true
        case kVK_UpArrow:
            if flags.contains(.option) { moveSelectionToSection(-1) } else { moveSelection(-1) }
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = selectedItem else { return true }
            if flags.isEmpty {
                run(item, actionIndex: 0)
            } else if flags == .command {
                run(item, actionIndex: 1)
            } else if let action = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
                perform(action, on: item)
            }
            return true
        case kVK_Escape:
            if !query.isEmpty && isAtRoot {
                query = ""
            } else if !isAtRoot {
                pop()
            } else {
                close()
            }
            return true
        case kVK_ANSI_K where flags == .command:
            toggleActionPanel()
            return true
        case kVK_ANSI_Comma where flags == .command:
            openSettings(currentScreen.moduleID.map { .module($0) })
            return true
        case kVK_ANSI_W where flags == .command:
            close()
            return true
        case kVK_Delete where flags.isEmpty && query.isEmpty && !isAtRoot:
            pop()
            return true
        case kVK_ANSI_LeftBracket where flags == .command:
            pop()
            return true
        default:
            break
        }

        if flags == .control {
            if chars == "n" || chars == "j" { moveSelection(1); return true }
            if chars == "p" { moveSelection(-1); return true }
        }

        if !flags.isEmpty, let item = selectedItem,
        let action = item.actions.first(where: { $0.shortcut?.matches(event) == true }) {
            perform(action, on: item)
            return true
        }
        return false
    }
}
