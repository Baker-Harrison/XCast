import AppKit
import Carbon.HIToolbox
import XCastKit

extension AgentSurface {
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = Int(event.keyCode)
        let character = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if !suggestions.isEmpty, flags.isEmpty || flags == .control {
            switch key {
            case kVK_DownArrow:
                suggestionIndex = min(suggestionIndex + 1, suggestions.count - 1); return true
            case kVK_UpArrow:
                suggestionIndex = max(suggestionIndex - 1, 0); return true
            case kVK_Tab, kVK_Return, kVK_ANSI_KeypadEnter:
                if suggestions.indices.contains(suggestionIndex) { accept(suggestions[suggestionIndex]) }
                return true
            default:
                break
            }
        }
        if let id = threadID, let request = store.session(for: id)?.transcript.pendingPermissions.first, !request.isQuestion {
            if flags == [.command, .shift], key == kVK_Return { store.session(for: id)?.answer(request, with: .allow); return true }
            if flags == [.command, .shift], key == kVK_Delete {
                store.session(for: id)?.answer(request, with: .deny("The user denied this action."))
                return true
            }
        }
        switch (flags, character) {
        case ([.command], "d"):
            if let id = threadID { store.setDone(id, !(thread?.isDone ?? false)) }
            return threadID != nil
        case ([.command], "n"):
            startNew(in: folder)
            return true
        case ([.command], "."):
            if let id = threadID { store.session(for: id)?.interrupt() }
            return true
        case ([.command], "o"):
            if threadID == nil { isFolderMenuOpen = true }
            return threadID == nil
        case ([.command, .shift], "m"):
            isModelMenuOpen.toggle()
            return true
        default:
            break
        }
        if flags == [.command, .option], key == kVK_DownArrow || key == kVK_UpArrow {
            if let next = neighbour(key == kVK_DownArrow ? 1 : -1) { open(next) }
            return true
        }
        return false
    }

    func respondToEscape() -> HostedEditor.EscapeResponse {
        if !suggestions.isEmpty {
            clearSuggestions()
            return .consumed
        }
        if isModelMenuOpen || isFolderMenuOpen {
            isModelMenuOpen = false
            isFolderMenuOpen = false
            return .consumed
        }
        return .exit
    }
}
