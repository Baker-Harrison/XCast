import AppKit
import XCastKit

enum SelectionPurpose: Sendable {
    case screenshot, recording, ocr, scrolling, timer

    var hint: String {
        switch self {
        case .screenshot: return "Drag to capture · Space: window mode · Enter: fullscreen · Esc: cancel"
        case .recording: return "Drag to select recording area · Space: window · Enter: fullscreen"
        case .ocr: return "Drag over text to recognize"
        case .scrolling: return "Drag to select the scrolling region"
        case .timer: return "Drag to select area for self-timer · Enter: fullscreen"
        }
    }
}

enum SelectionResult {
    case area(screen: NSScreen, rect: CGRect)
    case window(info: WindowInfo, screen: NSScreen)
    case fullscreen(screen: NSScreen)

    var screen: NSScreen {
        switch self {
        case .area(let s, _), .window(_, let s), .fullscreen(let s): return s
        }
    }
}

struct SelectionOutcome {
    let result: SelectionResult
    let snapshot: CGImage?
}

@MainActor
final class SelectionController {
    enum Mode { case area, window }

    unowned let services: CaptureServices
    let purpose: SelectionPurpose
    var mode: Mode
    let allowWindow: Bool
    var snapshots: [CGDirectDisplayID: CGImage] = [:]
    var windows: [SelectionWindow] = []
    let windowList: [WindowInfo]
    private var continuation: CheckedContinuation<Void, Never>?
    private var outcome: SelectionOutcome?

    var activeScreen: NSScreen?
    var dragStart: CGPoint?
    var selection: CGRect?
    var mouse: CGPoint = .zero
    var mouseScreen: NSScreen?
    var hovered: WindowInfo?
    var spaceHeld = false
    var lastDrag: CGPoint?
    var shiftHeld = false
    var optionHeld = false
    private var staleFlags: NSEvent.ModifierFlags = []

    init(services: CaptureServices, purpose: SelectionPurpose, startInWindowMode: Bool) {
        self.services = services
        self.purpose = purpose
        self.mode = startInWindowMode ? .window : .area
        self.allowWindow = purpose == .screenshot || purpose == .recording || purpose == .ocr
        self.windowList = services.screenCapture.onScreenWindows()
    }

    static func select(services: CaptureServices, purpose: SelectionPurpose, windowMode: Bool = false) async -> SelectionOutcome? {
        if services.activeSelection != nil { return nil }
        let c = SelectionController(services: services, purpose: purpose, startInWindowMode: windowMode)
        services.activeSelection = c
        services.screenCapture.prefetchShareable()
        if services.config.freezeScreen || services.config.showMagnifier {
            let ids = NSScreen.screens.map(\.displayID)
            let captures = ids.map { id in Task { (id, try? await services.screenCapture.captureDisplay(id, showCursor: false)) } }
            for capture in captures {
                let (id, image) = await capture.value
                if let image { c.snapshots[id] = image }
            }
            services.screenCapture.prefetchShareable()
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            c.continuation = done
            c.show()
        }
        return c.outcome
    }

    private func show() {
        let mouseLoc = NSEvent.mouseLocation
        for s in NSScreen.screens {
            let w = SelectionWindow(screen: s, controller: self)
            windows.append(w)
            w.orderFrontRegardless()
        }
        let keyWin = windows.first { NSMouseInRect(mouseLoc, $0.frame, false) } ?? windows.first
        keyWin?.makeKeyAndOrderFront(nil)
        keyWin?.makeFirstResponder(keyWin?.contentView)
        staleFlags = NSEvent.modifierFlags.intersection([.shift, .option])
        mouseScreen = NSScreen.under(mouseLoc)
        if let s = mouseScreen {
            mouse = CGPoint(x: mouseLoc.x - s.frame.minX, y: s.frame.maxY - mouseLoc.y)
        }
        updateHover()
        BackgroundCursor.allow(true)
        NSCursor.crosshair.set()
        redraw()
    }

    func redraw() { windows.forEach { ($0.contentView as? SelectionView)?.update() } }

    func finish(_ r: SelectionResult?) {
        let snap = r.flatMap { snapshots[$0.screen.displayID] }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        NSCursor.arrow.set()
        BackgroundCursor.allow(false)
        SelectionController.clearActive(services)
        outcome = r.map { SelectionOutcome(result: $0, snapshot: snap) }
        let done = continuation
        continuation = nil
        done?.resume()
    }

    func mouseMoved(_ p: CGPoint, screen: NSScreen) {
        mouse = p
        mouseScreen = screen
        if mode == .window { updateHover() }
        NSCursor.crosshair.set()
        redraw()
    }

    func updateHover() {
        guard let s = mouseScreen else { return }
        let g = s.cgGlobalRect(fromLocal: CGRect(origin: mouse, size: .zero)).origin
        hovered = windowList.first { $0.frame.contains(g) }
    }

    func mouseDown(_ p: CGPoint, screen: NSScreen) {
        mouse = p
        mouseScreen = screen
        if mode == .window { return }
        activeScreen = screen
        dragStart = p
        selection = nil
        lastDrag = p
    }

    func mouseDragged(_ p: CGPoint, screen: NSScreen) {
        guard mode == .area, let start = dragStart, let s = activeScreen else { return }
        let b = CGRect(origin: .zero, size: s.frame.size)
        let cp = CGPoint(x: min(max(p.x, 0), b.width), y: min(max(p.y, 0), b.height))
        mouse = cp
        mouseScreen = s
        if spaceHeld, var sel = selection, let last = lastDrag {
            sel.origin.x += cp.x - last.x
            sel.origin.y += cp.y - last.y
            sel.origin.x = min(max(0, sel.origin.x), b.width - sel.width)
            sel.origin.y = min(max(0, sel.origin.y), b.height - sel.height)
            selection = sel
            dragStart = CGPoint(x: start.x + cp.x - last.x, y: start.y + cp.y - last.y)
        } else {
            var dx = cp.x - start.x, dy = cp.y - start.y
            if shiftHeld {
                let m = max(abs(dx), abs(dy))
                dx = dx < 0 ? -m : m
                dy = dy < 0 ? -m : m
            }
            var r: CGRect
            if optionHeld {
                r = CGRect(x: start.x - abs(dx), y: start.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2)
            } else {
                r = CGRect(x: min(start.x, start.x + dx), y: min(start.y, start.y + dy), width: abs(dx), height: abs(dy))
            }
            selection = r.intersection(b).integral
        }
        lastDrag = cp
        redraw()
    }

    func mouseUp(_ p: CGPoint, screen: NSScreen) {
        if mode == .window {
            if let h = hovered {
                let s = screenFor(cgRect: h.frame) ?? screen
                finish(.window(info: h, screen: s))
            } else {
                finish(.fullscreen(screen: screen))
            }
            return
        }
        guard let s = activeScreen else { return }
        if let sel = selection, sel.width >= 4, sel.height >= 4 {
            finish(.area(screen: s, rect: sel))
        } else {
            dragStart = nil
            selection = nil
            redraw()
        }
    }

    func screenFor(cgRect: CGRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: a.frame.size)).intersection(cgRect).area <
                b.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: b.frame.size)).intersection(cgRect).area
        }
    }

    func keyDown(_ e: NSEvent) {
        switch Int(e.keyCode) {
        case 53: finish(nil)
        case 36, 76:
            finish(.fullscreen(screen: mouseScreen ?? NSScreen.under()))
        case 49:
            if dragStart != nil, selection != nil {
                spaceHeld = true
            } else if allowWindow {
                mode = mode == .area ? .window : .area
                updateHover()
                redraw()
            }
        default: break
        }
    }

    func keyUp(_ e: NSEvent) {
        if e.keyCode == 49 { spaceHeld = false }
    }

    func flagsChanged(_ e: NSEvent) {
        let flags = e.modifierFlags
        staleFlags.formIntersection(flags)
        shiftHeld = flags.contains(.shift) && !staleFlags.contains(.shift)
        optionHeld = flags.contains(.option) && !staleFlags.contains(.option)
    }

    private static func clearActive(_ services: CaptureServices) {
        services.activeSelection = nil
    }
}

extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
