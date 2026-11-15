import AppKit

/// Runs on the tap's own thread. Ordinary typing never waits on XCast's main thread: only keys
/// that could matter to the switcher (a trigger key with its hold modifier, or anything while the
/// switcher is open) hop to the main thread to be handled.
private func keyboardTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = EventTaps.shared.keyboardTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let gate = EventTaps.gate
    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
    guard gate.needsMain(type: type, keyCode: keyCode, flags: event.flags) else { return Unmanaged.passUnretained(event) }
    nonisolated(unsafe) let ev = event
    let consume = DispatchQueue.main.sync {
        MainActor.assumeIsolated { Switcher.shared.handle(type: type, event: ev) }
    }
    gate.record(type: type, keyCode: keyCode, consumed: consume)
    return consume ? nil : Unmanaged.passUnretained(event)
}

/// The little the keyboard tap's thread needs to know, kept in sync by the main thread.
final class TapGate: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var paused = false
    /// Trigger key code → the hold modifiers of each shortcut that uses it.
    private var triggers: [UInt16: [CGEventFlags]] = [:]
    private var consumedKeyUps = Set<UInt16>()

    func setActive(_ value: Bool) { lock.withLock { active = value } }
    func setPaused(_ value: Bool) { lock.withLock { paused = value } }

    func setTriggers(_ shortcuts: [ShortcutConfig]) {
        var map: [UInt16: [CGEventFlags]] = [:]
        for sc in shortcuts where sc.enabled && sc.nextKey.isSet {
            map[sc.nextKey.keyCode, default: []].append(Self.cgFlags(sc.holdFlags))
        }
        lock.withLock { triggers = map }
    }

    func needsMain(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        lock.withLock {
            if paused { return false }
            if active { return true }
            switch type {
            case .keyUp: return consumedKeyUps.contains(keyCode)
            case .keyDown:
                guard let holds = triggers[keyCode] else { return false }
                return holds.contains { flags.contains($0) }
            default: return false
            }
        }
    }

    func record(type: CGEventType, keyCode: UInt16, consumed: Bool) {
        lock.withLock {
            if type == .keyDown && consumed { consumedKeyUps.insert(keyCode) }
            if type == .keyUp { consumedKeyUps.remove(keyCode) }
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
    static let gate = TapGate()
    fileprivate(set) var keyboardTap: CFMachPort?
    fileprivate(set) var gestureTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var gestureSource: CFRunLoopSource?
    /// Set while the user records a shortcut in Settings so keystrokes reach the recorder.
    var paused = false { didSet { Self.gate.setPaused(paused) } }

    var isRunning: Bool { keyboardTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    @discardableResult
    func start() -> Bool {
        if keyboardTap == nil {
            let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: CGEventMask(mask), callback: keyboardTapCallback, userInfo: nil),
                  let src = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
            keyboardTap = tap
            keyboardSource = src
            // The tap gets its own thread, so a busy main thread never delays typing in other apps.
            // Invalidating the tap in stop() removes its only source, which ends the thread.
            nonisolated(unsafe) let t = tap, s = src
            let thread = Thread {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), s, .commonModes)
                CGEvent.tapEnable(tap: t, enable: true)
                CFRunLoopRun()
            }
            thread.name = "XCast Window Switcher keyboard tap"
            thread.qualityOfService = .userInteractive
            thread.start()
        } else if let tap = keyboardTap, !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        Self.gate.setTriggers(Preferences.shared.s.shortcuts)
        updateGestureTap()
        return true
    }

    /// Disables and removes both taps.
    func stop() {
        if let tap = keyboardTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let src = keyboardSource { CFRunLoopSourceInvalidate(src) }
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
