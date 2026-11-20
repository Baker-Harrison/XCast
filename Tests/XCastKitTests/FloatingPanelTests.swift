import AppKit
import Testing
@testable import XCastKit

@MainActor
struct FloatingPanelTests {
    @Test func floatingPanelsAreTransparentBorderlessAndNonActivating() {
        let panel = NSPanel.floating(frame: NSRect(x: 10, y: 20, width: 100, height: 50))
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.isOpaque)
        #expect(panel.backgroundColor == .clear)
        #expect(panel.hasShadow)
        #expect(panel.level == .statusBar)
        #expect(panel.frame.size == NSSize(width: 100, height: 50))
    }

    @Test func optionsAreApplied() {
        let content = NSView(frame: .zero)
        let panel = NSPanel.floating(
            frame: .zero,
            content: content,
            level: .popUpMenu,
            collectionBehavior: [.canJoinAllSpaces],
            hasShadow: false,
            movableByBackground: true,
            ignoresMouseEvents: true,
            isCaptureChrome: true
        )
        #expect(panel.contentView === content)
        #expect(panel.level == .popUpMenu)
        #expect(panel.collectionBehavior == [.canJoinAllSpaces])
        #expect(!panel.hasShadow)
        #expect(panel.isMovableByWindowBackground)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.identifier == CaptureChrome.identifier)
    }

    @Test func captureChromeIsOptIn() {
        #expect(NSPanel.floating(frame: .zero).identifier != CaptureChrome.identifier)
    }
}
