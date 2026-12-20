import Foundation
import IOKit
import XCastKit

enum Sysctl: Sendable {
    static func int(_ name: String) -> Int64? {
        var v: Int64 = 0, size = MemoryLayout<Int64>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? (size == 4 ? Int64(Int32(truncatingIfNeeded: v)) : v) : nil
    }
}

enum IOKitUtil: Sendable {
    static func forEach(matching name: String, _ body: (io_object_t) -> Void) {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iter) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iter) }
        var s = IOIteratorNext(iter)
        while s != 0 { body(s); IOObjectRelease(s); s = IOIteratorNext(iter) }
    }
    static func property(_ entry: io_object_t, _ key: String) -> Any? { IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
    static func properties(_ entry: io_object_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        return IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS ? props?.takeRetainedValue() as? [String: Any] : nil
    }
}

extension Dictionary where Key == String, Value == Any {
    func double(_ key: String) -> Double? { (self[key] as? NSNumber)?.doubleValue }
    func int(_ key: String) -> Int? { (self[key] as? NSNumber)?.intValue }
    func uint64(_ key: String) -> UInt64? { (self[key] as? NSNumber)?.uint64Value }
}

enum Shell: Sendable {
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5) async -> String? {
        await Task.detached(priority: .utility) {
            guard let out = try? Subprocess.capture(path, arguments: args, timeout: timeout), !out.timedOut else { return nil }
            return String(data: out.data, encoding: .utf8)
        }.value
    }
}
