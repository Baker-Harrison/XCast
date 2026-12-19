import Foundation
import XCastKit
import CMonitor

final class SMC {
    private var info: [String: (size: UInt32, type: String)] = [:]
    private var missing = Set<String>()
    let isAvailable: Bool

    init() {
        isAvailable = smc_open() == 0
    }

    private func meta(_ key: String) -> (size: UInt32, type: String)? {
        if let m = info[key] { return m }
        if missing.contains(key) { return nil }
        var size: UInt32 = 0
        var type = [CChar](repeating: 0, count: 5)
        guard smc_key_info(key, &size, &type) == 0, size > 0 else {
            missing.insert(key)
            return nil
        }
        let m = (size, String(nulTerminated: type))
        info[key] = m
        return m
    }

    func value(_ key: String) -> Double? {
        guard isAvailable, let m = meta(key) else { return nil }
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 32) { buf in
            buf.initialize(repeating: 0)
            guard let base = buf.baseAddress, smc_read_key(key, m.size, base) == 0 else { return nil }
            return Self.decode(type: m.type, size: Int(m.size), bytes: UnsafeBufferPointer(buf))
        }
    }

    static func decode(type: String, size: Int, bytes: [UInt8]) -> Double? {
        bytes.withUnsafeBufferPointer { decode(type: type, size: size, bytes: $0) }
    }

    static func decode(type: String, size: Int, bytes: UnsafeBufferPointer<UInt8>) -> Double? {
        func be16() -> UInt16 { UInt16(bytes[0]) << 8 | UInt16(bytes[1]) }
        switch type {
        case "flt ":
            guard size >= 4, bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "char":
            guard size >= 1, bytes.count >= 1 else { return nil }
            return Double(bytes[0])
        case "ui16":
            guard size >= 2, bytes.count >= 2 else { return nil }
            return Double(be16())
        case "ui32":
            guard size >= 4, bytes.count >= 4 else { return nil }
            let high = UInt32(bytes[0]) << 24
            let midHigh = UInt32(bytes[1]) << 16
            let midLow = UInt32(bytes[2]) << 8
            let low = UInt32(bytes[3])
            return Double(high | midHigh | midLow | low)
        case "si8 ":
            guard size >= 1, bytes.count >= 1 else { return nil }
            return Double(Int8(bitPattern: bytes[0]))
        case "si16":
            guard size >= 2, bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: be16()))
        default:
            let t = Array(type)
            guard t.count == 4, size >= 2, bytes.count >= 2, let frac = Int(String(t[3]), radix: 16) else { return nil }
            if type.hasPrefix("sp") { return Double(Int16(bitPattern: be16())) / Double(1 << frac) }
            if type.hasPrefix("fp") { return Double(be16()) / Double(1 << frac) }
            return nil
        }
    }
}
