import AppKit
import Synchronization
import XCastKit

struct TapKey: Sendable {
    let type: CGEventType
    let keyCode: UInt16
    let flags: CGEventFlags

    @MainActor
    var charactersIgnoringModifiers: String? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else { return nil }
        event.flags = flags
        return NSEvent(cgEvent: event)?.charactersIgnoringModifiers
    }
}

final class TapRouter: Sendable {
    let gate = TapGate()
    let handleKey: @MainActor @Sendable (TapKey) -> Bool
    let handleTouches: @MainActor @Sendable ([TouchSample]) -> Void
    let reenableGestureTap: @MainActor @Sendable () -> Void

    init(handleKey: @escaping @MainActor @Sendable (TapKey) -> Bool,
         handleTouches: @escaping @MainActor @Sendable ([TouchSample]) -> Void,
         reenableGestureTap: @escaping @MainActor @Sendable () -> Void) {
        self.handleKey = handleKey
        self.handleTouches = handleTouches
        self.reenableGestureTap = reenableGestureTap
    }

    var refcon: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    static func from(_ refcon: UnsafeMutableRawPointer?) -> TapRouter? {
        refcon.map { Unmanaged<TapRouter>.fromOpaque($0).takeUnretainedValue() }
    }
}

private func keyboardTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let router = TapRouter.from(refcon) else { return Unmanaged.passUnretained(event) }
    let gate = router.gate
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        gate.reenableKeyboardTap()
        return Unmanaged.passUnretained(event)
    }
    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
    guard gate.needsMain(type: type, keyCode: keyCode, flags: event.flags) else { return Unmanaged.passUnretained(event) }
    let key = TapKey(type: type, keyCode: keyCode, flags: event.flags)
    let handle = router.handleKey
    let consume = MainThread.blockingOnMain(timeout: EventTaps.mainWaitLimit, fallback: false) { handle(key) }
    gate.record(type: type, keyCode: keyCode, consumed: consume)
    return consume ? nil : Unmanaged.passUnretained(event)
}

final class TapGate: Sendable {
    private struct State {
        var active = false
        var paused = false
        var triggers: [UInt16: [CGEventFlags]] = [:]
        var consumedKeyUps = Set<UInt16>()
        var keyboardTap: CFMachPort?
        var gestureFingers = 0
        var gestureActive = false
    }

    private let state = Mutex(State())

    func setActive(_ value: Bool) { state.withLock { $0.active = value } }
    func setPaused(_ value: Bool) { state.withLock { $0.paused = value } }
    func setKeyboardTap(_ tap: CFMachPort?) { state.withLock { $0.keyboardTap = tap } }
    func setGestureFingers(_ count: Int) { state.withLock { $0.gestureFingers = count } }
    func setGestureActive(_ value: Bool) { state.withLock { $0.gestureActive = value } }

    func shouldForwardGesture(activeTouches: Int) -> Bool {
        state.withLock { s in
            guard s.gestureFingers > 0 else { return false }
            return s.gestureActive || activeTouches >= s.gestureFingers
        }
    }

    func reenableKeyboardTap() {
        if let tap = state.withLock({ $0.keyboardTap }) { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    func setTriggers(_ shortcuts: [ShortcutConfig]) {
        var map: [UInt16: [CGEventFlags]] = [:]
        for sc in shortcuts where sc.enabled && sc.nextKey.isSet {
            map[sc.nextKey.keyCode, default: []].append(Self.cgFlags(sc.holdFlags))
        }
        state.withLock { $0.triggers = map }
    }

    func needsMain(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        state.withLock { s in
            if s.paused { return false }
            if s.active { return true }
            switch type {
            case .keyUp: return s.consumedKeyUps.contains(keyCode)
            case .keyDown:
                guard let holds = s.triggers[keyCode] else { return false }
                return holds.contains { flags.contains($0) }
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

    private static func cgFlags(_ f: NSEvent.ModifierFlags) -> CGEventFlags {
        var out: CGEventFlags = []
        if f.contains(.command) { out.insert(.maskCommand) }
        if f.contains(.option) { out.insert(.maskAlternate) }
        if f.contains(.control) { out.insert(.maskControl) }
        if f.contains(.shift) { out.insert(.maskShift) }
        return out
    }
}

struct TouchSample: Sendable {
    let id: ObjectIdentifier
    let isActive: Bool
    let position: CGPoint
}

private func gestureTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let router = TapRouter.from(refcon) else { return Unmanaged.passUnretained(event) }
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainThread.fromAnyThread(router.reenableGestureTap)
        return Unmanaged.passUnretained(event)
    }
    guard let all = NSEvent(cgEvent: event)?.allTouches() else { return Unmanaged.passUnretained(event) }
    var activeCount = 0
    for touch in all where touch.phase != .ended && touch.phase != .cancelled { activeCount += 1 }
    guard router.gate.shouldForwardGesture(activeTouches: activeCount) else { return Unmanaged.passUnretained(event) }
    let touches = all.map {
        TouchSample(id: ObjectIdentifier($0.identity as AnyObject),
                    isActive: $0.phase != .ended && $0.phase != .cancelled,
                    position: $0.normalizedPosition)
    }
    let handle = router.handleTouches
    MainThread.fromAnyThread { handle(touches) }
    return Unmanaged.passUnretained(event)
}

@MainActor
final class EventTaps: ObservableObject {
    nonisolated static let mainWaitLimit: TimeInterval = 0.25
    private let prefs: SwitcherPreferences
    private var router: TapRouter?
    var gate: TapGate { route.gate }
    private var route: TapRouter {
        if let router { return router }
        let created = TapRouter(handleKey: { [weak self] in self?.onKey?($0) ?? false },
                                handleTouches: { [weak self] in self?.onTouches?($0) },
                                reenableGestureTap: { [weak self] in self?.reenableGestureTap() })
        router = created
        return created
    }
    var onKey: ((TapKey) -> Bool)?
    var onTouches: (([TouchSample]) -> Void)?

    init(prefs: SwitcherPreferences) {
        self.prefs = prefs
    }
    private var keyboardTap: CFMachPort?
    private var gestureTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var gestureSource: CFRunLoopSource?
    var paused = false { didSet { gate.setPaused(paused) } }

    var isRunning: Bool { keyboardTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    @discardableResult
    func start() -> Bool {
        if keyboardTap == nil {
            let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: CGEventMask(mask), callback: keyboardTapCallback, userInfo: route.refcon),
                let src = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
            keyboardTap = tap
            keyboardSource = src
            gate.setKeyboardTap(tap)
            let thread = Thread {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                CFRunLoopRun()
            }
            thread.name = "XCast Window Switcher keyboard tap"
            thread.qualityOfService = .userInteractive
            thread.start()
        } else if let tap = keyboardTap, !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        gate.setTriggers(prefs.value.shortcuts)
        updateGestureTap()
        return true
    }

    func stop() {
        if let tap = keyboardTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let src = keyboardSource { CFRunLoopSourceInvalidate(src) }
            CFMachPortInvalidate(tap)
        }
        gate.setKeyboardTap(nil)
        keyboardTap = nil
        keyboardSource = nil
        removeGestureTap()
        paused = false
    }

    func reenableGestureTap() {
        if let tap = gestureTap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func removeGestureTap() {
        guard let tap = gestureTap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let src = gestureSource { CFRunLoopSourceInvalidate(src) }
        CFMachPortInvalidate(tap)
        gestureTap = nil
        gestureSource = nil
    }

    func updateGestureTap() {
        let gesture = prefs.value.gesture
        let wanted = gesture != .disabled
        gate.setGestureFingers(wanted ? gesture.fingers : 0)
        if !wanted { gate.setGestureActive(false) }
        if wanted && gestureTap == nil {
            let mask = CGEventMask(NSEvent.EventTypeMask.gesture.rawValue)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                              eventsOfInterest: mask, callback: gestureTapCallback, userInfo: route.refcon) else { return }
            guard let src = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
            gestureTap = tap
            gestureSource = src
            let thread = Thread {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                CFRunLoopRun()
            }
            thread.name = "XCast Window Switcher gesture tap"
            thread.qualityOfService = .userInitiated
            thread.start()
        } else if !wanted {
            removeGestureTap()
        }
    }
}

@MainActor
final class GestureRecognizer {
    private let prefs: SwitcherPreferences
    private let gate: TapGate
    private let switcher: () -> Switcher
    private var startPositions: [ObjectIdentifier: CGPoint] = [:]
    private var accumulated: CGFloat = 0
    private var triggered = false
    private let step: CGFloat = 0.08

    init(prefs: SwitcherPreferences, gate: TapGate, switcher: @escaping () -> Switcher) {
        self.prefs = prefs
        self.gate = gate
        self.switcher = switcher
    }

    func handle(_ touches: [TouchSample]) {
        let gesture = prefs.value.gesture
        guard gesture != .disabled else { return }
        let active = touches.filter(\.isActive)
        if active.isEmpty {
            if triggered { switcher().gestureEnded() }
            reset()
            return
        }
        guard active.count == gesture.fingers else {
            if active.count < gesture.fingers && triggered { switcher().gestureEnded(); reset() }
            if active.count != gesture.fingers {
                startPositions = [:]
                accumulated = 0
                if !triggered { gate.setGestureActive(false) }
            }
            return
        }
        gate.setGestureActive(true)
        var delta: CGFloat = 0
        var current: [ObjectIdentifier: CGPoint] = [:]
        for t in active {
            current[t.id] = t.position
            if let start = startPositions[t.id] {
                delta += gesture.isVertical ? (t.position.y - start.y) : (t.position.x - start.x)
            }
        }
        delta /= CGFloat(active.count)
        startPositions = current
        if gesture.isVertical { delta = -delta }
        accumulated += delta
        if !triggered && abs(accumulated) > step {
            triggered = true
            gate.setGestureActive(true)
            switcher().gestureBegan(forward: accumulated > 0)
            accumulated = 0
        } else if triggered {
            while accumulated > step { switcher().gestureStep(forward: true); accumulated -= step }
            while accumulated < -step { switcher().gestureStep(forward: false); accumulated += step }
        }
    }

    private func reset() {
        startPositions = [:]
        accumulated = 0
        triggered = false
        gate.setGestureActive(false)
    }
}
