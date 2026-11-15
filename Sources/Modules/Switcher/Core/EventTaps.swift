import AppKit

private func keyboardTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = EventTaps.shared.keyboardTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if EventTaps.shared.paused { return Unmanaged.passUnretained(event) }
    let consume = MainActor.assumeIsolated { Switcher.shared.handle(type: type, event: event) }
    return consume ? nil : Unmanaged.passUnretained(event)
}

private func gestureTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = EventTaps.shared.gestureTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if let ns = NSEvent(cgEvent: event) {
        MainActor.assumeIsolated { GestureRecognizer.shared.handle(ns) }
    }
    return Unmanaged.passUnretained(event)
}

final class EventTaps {
    static let shared = EventTaps()
    fileprivate(set) var keyboardTap: CFMachPort?
    fileprivate(set) var gestureTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var gestureSource: CFRunLoopSource?
    /// Set while the user records a shortcut in Settings so keystrokes reach the recorder.
    var paused = false

    var isRunning: Bool { keyboardTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    @discardableResult
    func start() -> Bool {
        if keyboardTap == nil {
            let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: CGEventMask(mask), callback: keyboardTapCallback, userInfo: nil) else { return false }
            let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            keyboardTap = tap
            keyboardSource = src
        } else if let tap = keyboardTap, !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        updateGestureTap()
        return true
    }

    /// Disables and removes both taps.
    func stop() {
        if let tap = keyboardTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let src = keyboardSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
            CFMachPortInvalidate(tap)
        }
        keyboardTap = nil
        keyboardSource = nil
        removeGestureTap()
        paused = false
    }

    private func removeGestureTap() {
        guard let tap = gestureTap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let src = gestureSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        CFMachPortInvalidate(tap)
        gestureTap = nil
        gestureSource = nil
    }

    func updateGestureTap() {
        let wanted = Preferences.shared.s.gesture != .disabled
        if wanted && gestureTap == nil {
            let mask = CGEventMask(NSEvent.EventTypeMask.gesture.rawValue)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                              eventsOfInterest: mask, callback: gestureTapCallback, userInfo: nil) else { return }
            let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            gestureTap = tap
            gestureSource = src
        } else if !wanted {
            removeGestureTap()
        }
    }
}

/// Turns 3/4-finger trackpad swipes into switcher navigation.
@MainActor
final class GestureRecognizer {
    static let shared = GestureRecognizer()
    private var startPositions: [ObjectIdentifier: CGPoint] = [:]
    private var accumulated: CGFloat = 0
    private var triggered = false
    private let step: CGFloat = 0.08

    func handle(_ event: NSEvent) {
        let gesture = Preferences.shared.s.gesture
        guard gesture != .disabled else { return }
        let touches = event.allTouches()
        let active = touches.filter { $0.phase != .ended && $0.phase != .cancelled }
        if active.isEmpty {
            if triggered { Switcher.shared.gestureEnded() }
            reset()
            return
        }
        guard active.count == gesture.fingers else {
            if active.count < gesture.fingers && triggered { Switcher.shared.gestureEnded(); reset() }
            if active.count != gesture.fingers { startPositions = [:] }
            return
        }
        var delta: CGFloat = 0
        var current: [ObjectIdentifier: CGPoint] = [:]
        for t in active {
            let key = ObjectIdentifier(t.identity as AnyObject)
            current[key] = t.normalizedPosition
            if let start = startPositions[key] {
                delta += gesture.isVertical ? (t.normalizedPosition.y - start.y) : (t.normalizedPosition.x - start.x)
            }
        }
        delta /= CGFloat(active.count)
        startPositions = current
        // Vertical: swipe down moves forward.
        if gesture.isVertical { delta = -delta }
        accumulated += delta
        if !triggered && abs(accumulated) > step {
            triggered = true
            Switcher.shared.gestureBegan(forward: accumulated > 0)
            accumulated = 0
        } else if triggered {
            while accumulated > step { Switcher.shared.gestureStep(forward: true); accumulated -= step }
            while accumulated < -step { Switcher.shared.gestureStep(forward: false); accumulated += step }
        }
    }

    private func reset() {
        startPositions = [:]
        accumulated = 0
        triggered = false
    }
}
