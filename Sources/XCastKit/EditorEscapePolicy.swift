public enum EditorEscapeAction: Sendable, Equatable {
    case commitText
    case cancelCrop
    case confirmDiscard
    case exit
}

public enum EditorEscapePolicy {
    public static func action(isEditingText: Bool, isCropping: Bool, hasUnsavedChanges: Bool) -> EditorEscapeAction {
        if isEditingText { return .commitText }
        if isCropping { return .cancelCrop }
        if hasUnsavedChanges { return .confirmDiscard }
        return .exit
    }
}
