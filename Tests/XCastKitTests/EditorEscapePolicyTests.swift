import Testing
import XCastKit

struct EditorEscapePolicyTests {
    @Test func editingTextCommitsBeforeAnythingElse() {
        #expect(EditorEscapePolicy.action(isEditingText: true, isCropping: true, hasUnsavedChanges: true) == .commitText)
    }

    @Test func croppingIsCancelledBeforeAskingAboutChanges() {
        #expect(EditorEscapePolicy.action(isEditingText: false, isCropping: true, hasUnsavedChanges: true) == .cancelCrop)
    }

    @Test func unsavedChangesAskBeforeLeaving() {
        #expect(EditorEscapePolicy.action(isEditingText: false, isCropping: false, hasUnsavedChanges: true) == .confirmDiscard)
    }

    @Test func aCleanEditorLeavesOnTheFirstEscape() {
        #expect(EditorEscapePolicy.action(isEditingText: false, isCropping: false, hasUnsavedChanges: false) == .exit)
    }
}
