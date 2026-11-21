import Testing
@testable import XCastKit

@MainActor
struct ModuleContextTests {
    @Test func grantedPermissionsPassWithoutAskingTheHost() {
        let context = ModuleContext.sandboxed("ensure", granting: [.accessibility])
        #expect(context.ensure(.accessibility, for: "Test"))
        #expect(context.detachedHost?.requestedPermissions.isEmpty == true)
    }

    @Test func missingPermissionsAreRequestedThroughTheHost() {
        let context = ModuleContext.sandboxed("ensure-missing")
        #expect(!context.ensure(.screenRecording, for: "Test"))
        #expect(context.detachedHost?.requestedPermissions == [.screenRecording])
    }

    @Test func sandboxedContextsDoNotShareState() {
        let first = ModuleContext.sandboxed("shared")
        let second = ModuleContext.sandboxed("shared")
        first.preferences.set(true, forKey: "flag")
        #expect(!second.preferences.bool(forKey: "flag"))
        #expect(first.supportDirectory != second.supportDirectory)
    }

    @Test func commandModifiersLeaveTheOriginalUntouched() {
        let base = ModuleCommand(id: "a", title: "A", icon: .symbol("star", .red), action: .run { nil })
        let decorated = base.accessory("Active").badge("New").section("Today").metric(value: "1", caption: "x")
        #expect(base.presentation.accessory == nil)
        #expect(decorated.presentation.accessory == "Active")
        #expect(decorated.presentation.badge == "New")
        #expect(decorated.presentation.section == "Today")
        if case .metric(let value, _) = decorated.presentation.style { #expect(value == "1") } else { Issue.record("expected metric") }
    }

    @Test func previewIconsExposeTheirPath() {
        #expect(CommandIcon.preview("/tmp/a.png", fallback: "photo", .blue).previewPath == "/tmp/a.png")
        #expect(CommandIcon.fileIcon("/Applications/X.app", fallback: "app", .blue).previewPath == nil)
        #expect(CommandIcon.fileIcon(nil, fallback: "app", .blue).artwork == nil)
    }
}
