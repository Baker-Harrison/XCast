import AppKit
import Carbon.HIToolbox
import XCTest
import XCastKit
@testable import CaptureKit

@MainActor
final class CaptureKitTests: XCTestCase {
    private func sampleImage(width w: Int = 1200, height h: Int = 700) -> CGImage {
        let ctx = makeContext(width: w, height: h)!
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let s = NSAttributedString(string: "Hello Capture OCR test 42",
                                   attributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
        s.draw(at: CGPoint(x: 80, y: 500))
        for i in 0..<8 {
            NSColor(hue: CGFloat(i) / 8, saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
            NSRect(x: 80 + i * 130, y: 100, width: 110, height: 250).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    func testOCRRecognizesText() async {
        let text = await OCR.recognize(sampleImage())
        XCTAssertTrue(text.contains("Capture"), text)
        XCTAssertTrue(text.contains("42"), text)
    }

    private func annotation(at x: CGFloat) -> Annotation {
        Annotation(tool: .rect, start: CGPoint(x: x, y: 10), end: CGPoint(x: x + 40, y: 50), color: .systemRed, lineWidth: 4)
    }

    func testFreshCanvasIsClean() {
        let canvas = CanvasView(image: sampleImage(), scale: 2, model: EditorModel())
        XCTAssertFalse(canvas.dirty)
    }

    func testAddingAnnotationMakesCanvasDirtyAndSavingCleansIt() {
        let canvas = CanvasView(image: sampleImage(), scale: 2, model: EditorModel())
        canvas.pushUndo()
        canvas.state.annotations.append(annotation(at: 20))
        XCTAssertTrue(canvas.dirty)
        canvas.markClean()
        XCTAssertFalse(canvas.dirty)
    }

    func testUndoingBackToTheSavedStateIsClean() {
        let canvas = CanvasView(image: sampleImage(), scale: 2, model: EditorModel())
        canvas.pushUndo()
        canvas.state.annotations.append(annotation(at: 20))
        canvas.undo()
        XCTAssertFalse(canvas.dirty)
    }

    func testRecordingUndoWithoutChangingAnythingStaysClean() {
        let canvas = CanvasView(image: sampleImage(), scale: 2, model: EditorModel())
        canvas.pushUndo()
        XCTAssertFalse(canvas.dirty)
    }

    func testChangingTheBackgroundMakesCanvasDirty() {
        let model = EditorModel()
        let canvas = CanvasView(image: sampleImage(), scale: 2, model: model)
        model.bg.enabled = true
        XCTAssertTrue(canvas.dirty)
    }

    func testRendersEveryAnnotationTool() {
        let base = sampleImage()
        let model = EditorModel()
        let canvas = CanvasView(image: base, scale: 2, model: model)
        func a(_ t: Tool, _ s: CGPoint, _ e: CGPoint) -> Annotation {
            Annotation(tool: t, start: s, end: e, color: .systemRed, lineWidth: 6)
        }
        var anns: [Annotation] = [
            a(.arrow, CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 300)),
            a(.rect, CGPoint(x: 450, y: 80), CGPoint(x: 700, y: 200)),
            a(.ellipse, CGPoint(x: 750, y: 80), CGPoint(x: 950, y: 200)),
            a(.line, CGPoint(x: 100, y: 650), CGPoint(x: 600, y: 650)),
            a(.blur, CGPoint(x: 80, y: 360), CGPoint(x: 400, y: 600)),
            a(.pixelate, CGPoint(x: 420, y: 360), CGPoint(x: 700, y: 600)),
            a(.spotlight, CGPoint(x: 720, y: 360), CGPoint(x: 1100, y: 600)),
            a(.filledRect, CGPoint(x: 1050, y: 20), CGPoint(x: 1180, y: 60)),
        ]
        var pen = a(.pen, .zero, .zero)
        pen.points = (0..<40).map { CGPoint(x: 800 + Double($0) * 8, y: 250 + sin(Double($0) / 3) * 30) }
        anns.append(pen)
        var text = a(.text, CGPoint(x: 600, y: 620), CGPoint(x: 600, y: 620))
        text.text = "Annotated!"
        text.fontSize = 40
        anns.append(text)
        for i in 1...3 {
            var c = a(.counter, CGPoint(x: 1000 + i * 50, y: 650), .zero)
            c.number = i
            c.fontSize = 30
            anns.append(c)
        }
        canvas.state.annotations = anns
        let out = canvas.renderFinal()
        XCTAssertEqual(out?.width, base.width)
        XCTAssertEqual(out?.height, base.height)

        model.bg.enabled = true
        model.bg.padding = 100
        model.bg.aspect = .sixteenNine
        canvas.state.crop = CGRect(x: 50, y: 50, width: 900, height: 600)
        let framed = canvas.renderFinal()
        XCTAssertNotNil(framed)
        if let framed {
            XCTAssertEqual(CGFloat(framed.width) / CGFloat(framed.height), 16.0 / 9, accuracy: 0.01)
        }
    }

    func testEncodesEveryFormat() {
        let base = sampleImage()
        for f in ImageFormat.allCases {
            XCTAssertGreaterThan(ImageExport.data(base, format: f, quality: 0.9)?.count ?? 0, 1000, f.rawValue)
        }
    }

    func testScrollStitchingFindsOffset() {
        let tall = makeContext(width: 400, height: 2000)!
        for y in stride(from: 0, to: 2000, by: 20) {
            tall.setFillColor(NSColor(hue: CGFloat((y * 7) % 360) / 360, saturation: 0.6,
                                      brightness: CGFloat(0.4 + Double((y / 20) % 5) * 0.1), alpha: 1).cgColor)
            tall.fill(CGRect(x: CGFloat((y * 13) % 200), y: CGFloat(y), width: 200, height: 20))
        }
        let img = tall.makeImage()!
        let f1 = img.cropping(to: CGRect(x: 0, y: 0, width: 400, height: 600))!
        let f2 = img.cropping(to: CGRect(x: 0, y: 237, width: 400, height: 600))!
        XCTAssertEqual(Stitcher.offset(prev: f1, next: f2), 237)
        XCTAssertEqual(Stitcher.offset(prev: f1, next: f1), 0)
    }

    func testWindowBackground() {
        var bg = BackgroundSettings()
        bg.enabled = true
        XCTAssertNotNil(BackgroundRenderer.apply(bg, to: sampleImage()))
    }

    func testDefaultShortcuts() {
        let cs = UInt32(cmdKey | shiftKey), co = UInt32(controlKey | optionKey)
        XCTAssertEqual(HotkeyAction.captureArea.defaultHotkey(useSystemShortcuts: true),
                       HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: cs))
        XCTAssertEqual(HotkeyAction.captureArea.defaultHotkey(useSystemShortcuts: false),
                       HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: co))
        XCTAssertEqual(HotkeyAction.allInOne.defaultHotkey(useSystemShortcuts: true),
                       HotKeyCombo(keyCode: UInt32(kVK_ANSI_1), carbonModifiers: co))
        XCTAssertEqual(HotKeyCombo(keyCode: UInt32(kVK_ANSI_4), carbonModifiers: cs).modifierString, "⇧⌘")
        XCTAssertNil(HotkeyAction.pinClipboard.defaultHotkey(useSystemShortcuts: true))
    }

    func testReadsLegacyShortcutFormat() throws {
        let store = PreferenceStore.isolated(named: "capture-hotkey-\(UUID().uuidString)")
        let manager = HotkeyManager(preferences: store, useSystemShortcuts: { true })
        let legacy = #"{"keyCode":35,"modifiers":4352}"#.data(using: .utf8)!
        store.set(legacy, forKey: "capture.hotkey.pinClipboard")
        XCTAssertEqual(manager.hotkey(for: .pinClipboard), HotKeyCombo(keyCode: 35, carbonModifiers: 4352))
    }

    func testParsesTimerQueries() {
        XCTAssertEqual(CaptureModule.parseTimer("timer 10"), 10)
        XCTAssertEqual(CaptureModule.parseTimer("self-timer 3s"), 3)
        XCTAssertEqual(CaptureModule.parseTimer("screenshot in 5 seconds"), 5)
        XCTAssertNil(CaptureModule.parseTimer("timer"))
        XCTAssertNil(CaptureModule.parseTimer("timer 500"))
    }
}
