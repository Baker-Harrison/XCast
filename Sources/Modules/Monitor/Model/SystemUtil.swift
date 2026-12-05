import Foundation
import XCastKit
import IOKit
import Synchronization

enum Sysctl: Sendable {
    static func int(_ name: String) -> Int64? {
        var v: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &v, &size, nil, 0) == 0 else { return nil }
        return size == 4 ? Int64(Int32(truncatingIfNeeded: v)) : v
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
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = args
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let timedOut = Mutex(false)
                let deadline = DispatchWorkItem {
                    guard process.isRunning else { return }
                    timedOut.withLock { $0 = true }
                    process.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()
                let result = timedOut.withLock { $0 } ? nil : String(data: data, encoding: .utf8)
                continuation.resume(returning: result)
            }
        }
    }
}
