import AppKit
import Synchronization
import XCastKit

struct TapKey: Sendable {
    let type: CGEventType, keyCode: UInt16, flags: CGEventFlags

    @MainActor
    var charactersIgnoringModifiers: String? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else { return nil }
        event.flags = flags
        return NSEvent(cgEvent: event)?.charactersIgnoringModifiers
    }
}

struct TouchSample: Sendable {
    let id: ObjectIdentifier, isActive: Bool, position: CGPoint
}

final class TapRouter: Sendable {
    let gate = TapGate()
    let handleKey: @MainActor @Sendable (TapKey) -> Bool
    let handleTouches: @MainActor @Sendable ([TouchSample]) -> Void
    let reenableGestureTap: @MainActor @Sendable () -> Void

    init(handleKey: @escaping @MainActor @Sendable (TapKey) -> Bool,
         handleTouches: @escaping @MainActor @Sendable ([TouchSample]) -> Void,
         reenableGestureTap: @escaping @MainActor @Sendable () -> Void) {
        self.handleKey = handleKey; self.handleTouches = handleTouches; self.reenableGestureTap = reenableGestureTap
    }

    var refcon: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
    static func from(_ refcon: UnsafeMutableRawPointer?) -> TapRouter? {
        refcon.map { Unmanaged<TapRouter>.fromOpaque($0).takeUnretainedValue() }
    }
}

private func keyboardTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let router = TapRouter.from(refcon) else { return Unmanaged.passUnretained(event) }
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        router.gate.reenableKeyboardTap()
        return Unmanaged.passUnretained(event)
    }
    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
    guard router.gate.needsMain(type: type, keyCode: keyCode, flags: event.flags) else { return Unmanaged.passUnretained(event) }
    let key = TapKey(type: type, keyCode: keyCode, flags: event.flags), handle = router.handleKey
    let consume = MainThread.blockingOnMain(timeout: EventTaps.mainWaitLimit, fallback: false) { handle(key) }
    router.gate.record(type: type, keyCode: keyCode, consumed: consume)
    return consume ? nil : Unmanaged.passUnretained(event)
}

private func gestureTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let router = TapRouter.from(refcon) else { return Unmanaged.passUnretained(event) }
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainThread.fromAnyThread(router.reenableGestureTap)
        return Unmanaged.passUnretained(event)
    }
    guard let all = NSEvent(cgEvent: event)?.allTouches() else { return Unmanaged.passUnretained(event) }
    let activeCount = all.reduce(0) { $0 + ($1.phase != .ended && $1.phase != .cancelled ? 1 : 0) }
    guard router.gate.shouldForwardGesture(activeTouches: activeCount) else { return Unmanaged.passUnretained(event) }
    let touches = all.map { TouchSample(id: ObjectIdentifier($0.identity as AnyObject), isActive: $0.phase != .ended && $0.phase != .cancelled, position: $0.normalizedPosition) }
    let handle = router.handleTouches
    MainThread.fromAnyThread { handle(touches) }
    return Unmanaged.passUnretained(event)
}

final class TapGate: Sendable {
    private struct State {
        var active = false, paused = false, gestureFingers = 0, gestureActive = false
        var triggers: [UInt16: [CGEventFlags]] = [:], consumedKeyUps = Set<UInt16>()
        var keyboardTap: CFMachPort?
    }

    private let state = Mutex(State())
    func setActive(_ v: Bool) { state.withLock { $0.active = v } }
    func setPaused(_ v: Bool) { state.withLock { $0.paused = v } }
    func setKeyboardTap(_ tap: CFMachPort?) { state.withLock { $0.keyboardTap = tap } }
    func setGestureFingers(_ count: Int) { state.withLock { $0.gestureFingers = count } }
    func setGestureActive(_ v: Bool) { state.withLock { $0.gestureActive = v } }
    func shouldForwardGesture(activeTouches: Int) -> Bool { state.withLock { $0.gestureFingers > 0 && ($0.gestureActive || activeTouches >= $0.gestureFingers) } }
    func reenableKeyboardTap() { if let tap = state.withLock({ $0.keyboardTap }) { CGEvent.tapEnable(tap: tap, enable: true) } }

    func setTriggers(_ shortcuts: [ShortcutConfig]) {
        var map: [UInt16: [CGEventFlags]] = [:]
        for sc in shortcuts where sc.enabled && sc.nextKey.isSet { map[sc.nextKey.keyCode, default: []].append(sc.holdFlags.cgEventFlags) }
        state.withLock { $0.triggers = map }
    }

    func needsMain(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        state.withLock { s in
            if s.paused { return false }
            if s.active { return true }
            switch type {
            case .keyUp: return s.consumedKeyUps.contains(keyCode)
            case .keyDown: return s.triggers[keyCode]?.contains { flags.contains($0) } ?? false
            default: return false
            }
        }
    }

    func record(type: CGEventType, keyCode: UInt16, consumed: Bool) {
        state.withLock { s in
            if type == .keyDown && consumed { s.consumedKeyUps.insert(keyCode) }
            if type == .keyUp { s.consumedKeyUps.remove(keyCode) }
        }
    }
}

private final class TapLoopState: Sendable {
    private let state = Mutex<(bits: Int, stopped: Bool)>((0, false))

    func enter(_ runLoop: CFRunLoop) -> Bool {
        state.withLock { s in
            if s.stopped { return false }
            s.bits = Int(bitPattern: Unmanaged.passRetained(runLoop).toOpaque())
            return true
        }
    }

    func exit() {
        let bits = state.withLock { s -> Int in let b = s.bits; s.bits = 0; return b }
        if let ptr = UnsafeMutableRawPointer(bitPattern: bits) { Unmanaged<CFRunLoop>.fromOpaque(ptr).release() }
    }

    func stop() {
        let bits = state.withLock { s -> Int in s.stopped = true; let b = s.bits; s.bits = 0; return b }
        if let ptr = UnsafeMutableRawPointer(bitPattern: bits) { CFRunLoopStop(Unmanaged<CFRunLoop>.fromOpaque(ptr).takeRetainedValue()) }
    }
}

@MainActor
private final class EventTapHandle {
    let tap: CFMachPort
    private let source: CFRunLoopSource
    private let loopState = TapLoopState()

    init?(mask: CGEventMask, options: CGEventTapOptions, callback: CGEventTapCallBack, userInfo: UnsafeMutableRawPointer, name: String, qos: QualityOfService) {
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                                          eventsOfInterest: mask, callback: callback, userInfo: userInfo),
              let src = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return nil }
        self.tap = tap; source = src
        let loopState = self.loopState
        let thread = Thread {
            guard let rl = CFRunLoopGetCurrent(), loopState.enter(rl) else { return }
            CFRunLoopAddSource(rl, src, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
            loopState.exit()
        }
        thread.name = name; thread.qualityOfService = qos; thread.start()
    }

    var isEnabled: Bool { CGEvent.tapIsEnabled(tap: tap) }
    func reenable() { CGEvent.tapEnable(tap: tap, enable: true) }
    func stop() { CGEvent.tapEnable(tap: tap, enable: false); CFRunLoopSourceInvalidate(source); CFMachPortInvalidate(tap); loopState.stop() }
}

@MainActor
final class EventTaps: ObservableObject {
    nonisolated static let mainWaitLimit: TimeInterval = 0.25
    private let prefs: SwitcherPreferences
    private var router: TapRouter?
    private var keyboardHandle: EventTapHandle?
    private var gestureHandle: EventTapHandle?
    var onKey: ((TapKey) -> Bool)?
    var onTouches: (([TouchSample]) -> Void)?
    var paused = false { didSet { gate.setPaused(paused) } }
    var isRunning: Bool { keyboardHandle?.isEnabled ?? false }
    var gate: TapGate { route.gate }

    private var route: TapRouter {
        if let router { return router }
        let created = TapRouter(handleKey: { [weak self] in self?.onKey?($0) ?? false },
                                handleTouches: { [weak self] in self?.onTouches?($0) },
                                reenableGestureTap: { [weak self] in self?.gestureHandle?.reenable() })
        router = created; return created
    }

    init(prefs: SwitcherPreferences) { self.prefs = prefs }

    @discardableResult
    func start() -> Bool {
        if let handle = keyboardHandle {
            if !handle.isEnabled { handle.reenable() }
        } else {
            let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue))
            guard let handle = EventTapHandle(mask: mask, options: .defaultTap, callback: keyboardTapCallback,
                                              userInfo: route.refcon, name: "XCast Window Switcher keyboard tap", qos: .userInteractive) else { return false }
            keyboardHandle = handle; gate.setKeyboardTap(handle.tap)
        }
        gate.setTriggers(prefs.value.shortcuts)
        updateGestureTap()
        return keyboardReady
    }

    var keyboardReady: Bool { keyboardHandle?.isEnabled == true }

    func stop() {
        keyboardHandle?.stop(); keyboardHandle = nil; gate.setKeyboardTap(nil)
        gestureHandle?.stop(); gestureHandle = nil; paused = false
    }

    func updateGestureTap() {
        let gesture = prefs.value.gesture, wanted = gesture != .disabled
        gate.setGestureFingers(wanted ? gesture.fingers : 0)
        if !wanted {
            gate.setGestureActive(false); gestureHandle?.stop(); gestureHandle = nil
        } else if gestureHandle == nil {
            gestureHandle = EventTapHandle(mask: CGEventMask(NSEvent.EventTypeMask.gesture.rawValue), options: .listenOnly,
                                           callback: gestureTapCallback, userInfo: route.refcon, name: "XCast Window Switcher gesture tap", qos: .userInitiated)
        }
    }
}

@MainActor
final class GestureRecognizer {
    private let prefs: SwitcherPreferences
    private let gate: TapGate
    private let switcher: () -> Switcher
    private var startPositions: [ObjectIdentifier: CGPoint] = [:]
    private var accumulated: CGFloat = 0, triggered = false
    private let step: CGFloat = 0.08

    init(prefs: SwitcherPreferences, gate: TapGate, switcher: @escaping () -> Switcher) {
        self.prefs = prefs; self.gate = gate; self.switcher = switcher
    }

    func handle(_ touches: [TouchSample]) {
        let gesture = prefs.value.gesture
        guard gesture != .disabled else { return }
        let active = touches.filter(\.isActive)
        if active.isEmpty { if triggered { switcher().gestureEnded() }; reset(); return }
        guard active.count == gesture.fingers else {
            if active.count < gesture.fingers && triggered { switcher().gestureEnded(); reset() }
            startPositions = [:]; accumulated = 0
            if !triggered { gate.setGestureActive(false) }
            return
        }
        gate.setGestureActive(true)
        var delta: CGFloat = 0, current: [ObjectIdentifier: CGPoint] = [:]
        for t in active {
            current[t.id] = t.position
            if let start = startPositions[t.id] { delta += gesture.isVertical ? (t.position.y - start.y) : (t.position.x - start.x) }
        }
        startPositions = current
        accumulated += (gesture.isVertical ? -delta : delta) / CGFloat(active.count)
        if !triggered && abs(accumulated) > step {
            triggered = true; switcher().gestureBegan(forward: accumulated > 0); accumulated = 0
        } else if triggered {
            while accumulated > step { switcher().gestureStep(forward: true); accumulated -= step }
            while accumulated < -step { switcher().gestureStep(forward: false); accumulated += step }
        }
    }

    private func reset() { startPositions = [:]; accumulated = 0; triggered = false; gate.setGestureActive(false) }
}
