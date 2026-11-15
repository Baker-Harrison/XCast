import AppKit
import ApplicationServices
import Carbon

// Private APIs used by window switchers on macOS. Everything that is not guaranteed to be
// exported by a public framework is resolved lazily via dlsym so a missing symbol degrades
// gracefully instead of crashing at launch.

typealias CGSConnectionID = UInt32
typealias CGSSpaceID = UInt64

@_silgen_name("_AXUIElementGetWindow")
@discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSCopyManagedDisplaySpaces")
func CGSCopyManagedDisplaySpaces(_ cid: CGSConnectionID) -> CFArray

@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ cid: CGSConnectionID, _ mask: Int32, _ wids: CFArray) -> CFArray

@_silgen_name("CGSGetActiveSpace")
func CGSGetActiveSpace(_ cid: CGSConnectionID) -> CGSSpaceID

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
@discardableResult
func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError

@_silgen_name("CGSIsSymbolicHotKeyEnabled")
func CGSIsSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool

/// Spaces mask: current + others + user spaces.
let kCGSAllSpacesMask: Int32 = 0x7

/// macOS "symbolic hotkeys" we may need to disable so the system switcher doesn't eat our shortcut.
enum SymbolicHotKey: Int32, CaseIterable {
    case commandTab = 1
    case commandShiftTab = 2
    case commandKeyAboveTab = 6
}

// MARK: - dlsym-resolved functions

private let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
private let hiServices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY)

private func sym<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, as: T.Type) -> T? {
    let h = handle ?? UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
    guard let p = dlsym(h, name) else { return nil }
    return unsafeBitCast(p, to: T.self)
}

typealias ProcessSerialNumberRaw = ProcessSerialNumber

private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumberRaw>) -> OSStatus
private typealias SLPSSetFrontProcessWithOptionsFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumberRaw>, CGWindowID, UInt32) -> CGError
private typealias SLPSPostEventRecordToFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumberRaw>, UnsafeMutablePointer<UInt8>) -> CGError
private typealias AXUIElementCreateWithRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

private let getProcessForPIDFn = sym(hiServices, "GetProcessForPID", as: GetProcessForPIDFn.self)
private let slpsSetFrontProcessWithOptions = sym(skyLight, "_SLPSSetFrontProcessWithOptions", as: SLPSSetFrontProcessWithOptionsFn.self)
private let slpsPostEventRecordTo = sym(skyLight, "SLPSPostEventRecordTo", as: SLPSPostEventRecordToFn.self)
private let axCreateWithRemoteToken = sym(hiServices, "_AXUIElementCreateWithRemoteToken", as: AXUIElementCreateWithRemoteTokenFn.self)

enum PrivateAPI {
    static func psn(for pid: pid_t) -> ProcessSerialNumberRaw? {
        guard let fn = getProcessForPIDFn else { return nil }
        var psn = ProcessSerialNumber()
        return fn(pid, &psn) == noErr ? psn : nil
    }

    /// Brings a specific window of a process to the front, switching Space if needed.
    /// Returns false if the private API isn't available.
    @discardableResult
    static func focus(pid: pid_t, windowId: CGWindowID) -> Bool {
        guard var psn = psn(for: pid), let setFront = slpsSetFrontProcessWithOptions else { return false }
        let kCPSUserGenerated: UInt32 = 0x200
        _ = setFront(&psn, windowId, kCPSUserGenerated)
        makeKeyWindow(&psn, windowId)
        return true
    }

    /// Synthesizes the window-server events that make a window the key window.
    /// Based on the technique documented by the yabai / Hammerspoon / AltTab projects.
    private static func makeKeyWindow(_ psn: inout ProcessSerialNumberRaw, _ wid: CGWindowID) {
        guard let post = slpsPostEventRecordTo else { return }
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        var w = wid
        withUnsafeBytes(of: &w) { raw in
            for i in 0..<4 { bytes[0x3c + i] = raw[i] }
        }
        for i in 0x20..<0x30 { bytes[i] = 0xff }
        bytes[0x08] = 0x01
        _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
        bytes[0x08] = 0x02
        _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
    }

    static var canCreateRemoteTokens: Bool { axCreateWithRemoteToken != nil }

    /// Creates an AXUIElement for a given element id inside a process. Used to discover windows
    /// living on other Spaces, which kAXWindowsAttribute doesn't return.
    static func axElement(pid: pid_t, elementId: UInt64) -> AXUIElement? {
        guard let create = axCreateWithRemoteToken else { return nil }
        var data = Data(count: 20)
        data.withUnsafeMutableBytes { raw in
            raw.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
            raw.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            raw.storeBytes(of: Int32(0x636f636f), toByteOffset: 8, as: Int32.self)
            raw.storeBytes(of: elementId, toByteOffset: 12, as: UInt64.self)
        }
        return create(data as CFData)?.takeRetainedValue()
    }
}
