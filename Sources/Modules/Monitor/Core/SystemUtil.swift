import Foundation
import XCastKit
import IOKit
import Synchronization

enum Sysctl: Sendable {
    static func int(_ name: String) -> Int64? {
        var v: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &v, &size, nil, 0) == 0 else { return nil }
        if size == 4 { return Int64(Int32(truncatingIfNeeded: v)) }
        return v
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(nulTerminated: buf)
    }
}

enum IOKitUtil: Sendable {
    static func forEach(matching name: String, _ body: (io_object_t) -> Void) {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iter) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iter) }
        var s = IOIteratorNext(iter)
        while s != 0 {
            body(s)
            IOObjectRelease(s)
            s = IOIteratorNext(iter)
        }
    }

    static func property(_ entry: io_object_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func properties(_ entry: io_object_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return dict
    }
}

extension Dictionary where Key == String, Value == Any {
    func num(_ key: String) -> NSNumber? { self[key] as? NSNumber }
    func double(_ key: String) -> Double? { num(key)?.doubleValue }
    func int(_ key: String) -> Int? { num(key)?.intValue }
    func uint64(_ key: String) -> UInt64? { num(key)?.uint64Value }
}

enum Shell: Sendable {
    /// Runs a command synchronously and returns stdout (nil on failure or timeout).
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let deadline = DispatchTime.now() + timeout
        let group = DispatchGroup()
        let output = ShellOutput()
        let reader = out.fileHandleForReading
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            output.store(reader.readDataToEndOfFile())
            group.leave()
        }
        if group.wait(timeout: deadline) == .timedOut {
            p.terminate()
            return nil
        }
        p.waitUntilExit()
        return String(data: output.data, encoding: .utf8)
    }
}

final class ShellOutput: Sendable {
    private let value = Mutex(Data())
    func store(_ data: Data) { value.withLock { $0 = data } }
    var data: Data { value.withLock { $0 } }
}
