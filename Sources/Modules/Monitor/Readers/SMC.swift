import Foundation
import CMonitor

/// Thin wrapper over the C SMC bridge. Not thread-safe: call from the sampler queue only.
final class SMC {
    static let shared = SMC()

    private var info: [String: (size: UInt32, type: String)] = [:]
    private var missing = Set<String>()
    private(set) lazy var keys: [String] = loadKeys()
    let isAvailable: Bool

    private init() {
        isAvailable = smc_open() == 0
    }

    private func loadKeys() -> [String] {
        guard isAvailable else { return [] }
        let count = smc_key_count()
        var result: [String] = []
        result.reserveCapacity(Int(count))
        var buf = [CChar](repeating: 0, count: 5)
        for i in 0..<count {
            if smc_key_at_index(i, &buf) == 0 {
                result.append(String(cString: buf))
            }
        }
        return result
    }

    func type(of key: String) -> String? { meta(key)?.type }

    private func meta(_ key: String) -> (size: UInt32, type: String)? {
        if let m = info[key] { return m }
        if missing.contains(key) { return nil }
        var size: UInt32 = 0
        var type = [CChar](repeating: 0, count: 5)
        guard smc_key_info(key, &size, &type) == 0, size > 0 else {
            missing.insert(key)
            return nil
        }
        let m = (size, String(cString: type))
        info[key] = m
        return m
    }

    func value(_ key: String) -> Double? {
        guard isAvailable, let m = meta(key) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard smc_read_key(key, m.size, &bytes) == 0 else { return nil }
        return Self.decode(type: m.type, size: Int(m.size), bytes: bytes)
    }

    static func decode(type: String, size: Int, bytes: [UInt8]) -> Double? {
        let t = Array(type)
        func be16() -> UInt16 { UInt16(bytes[0]) << 8 | UInt16(bytes[1]) }
        switch type {
        case "flt ":
            guard size >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "char": return Double(bytes[0])
        case "ui16": return Double(be16())
        case "ui32":
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        case "si8 ": return Double(Int8(bitPattern: bytes[0]))
        case "si16": return Double(Int16(bitPattern: be16()))
        default:
            // Fixed point: "spXY" signed / "fpXY" unsigned, Y (hex) = fraction bits.
            guard t.count == 4, size >= 2, let frac = Int(String(t[3]), radix: 16) else { return nil }
            if type.hasPrefix("sp") { return Double(Int16(bitPattern: be16())) / Double(1 << frac) }
            if type.hasPrefix("fp") { return Double(be16()) / Double(1 << frac) }
            return nil
        }
    }
}
