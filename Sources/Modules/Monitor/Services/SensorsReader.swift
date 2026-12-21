import CMonitor
import Foundation
import XCastKit

struct FanReading: Identifiable, Equatable, Sendable { let id: Int, name: String, rpm: Double }
struct SensorsSample: Equatable, Sendable {
    var fans: [FanReading] = [], cpu: Double?, gpu: Double?, ssd: Double?, battery: Double?, systemPower: Double?
}

final class SMC {
    private var info: [String: (size: UInt32, type: String)] = [:], missing = Set<String>()
    let isAvailable = smc_open() == 0

    func value(_ key: String) -> Double? {
        guard isAvailable else { return nil }
        let m: (size: UInt32, type: String)
        if let cached = info[key] { m = cached }
        else if missing.contains(key) { return nil }
        else {
            var size: UInt32 = 0, type = [CChar](repeating: 0, count: 5)
            guard smc_key_info(key, &size, &type) == 0, size > 0 else { missing.insert(key); return nil }
            m = (size, String(nulTerminated: type)); info[key] = m
        }
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 32) { buf in
            buf.initialize(repeating: 0)
            guard let base = buf.baseAddress, smc_read_key(key, m.size, base) == 0 else { return nil }
            return Self.decode(type: m.type, size: Int(m.size), bytes: UnsafeBufferPointer(buf))
        }
    }

    static func decode(type: String, size: Int, bytes: [UInt8]) -> Double? { bytes.withUnsafeBufferPointer { decode(type: type, size: size, bytes: $0) } }

    static func decode(type: String, size: Int, bytes: UnsafeBufferPointer<UInt8>) -> Double? {
        func be16() -> UInt16 { UInt16(bytes[0]) << 8 | UInt16(bytes[1]) }
        switch type {
        case "flt ": return size >= 4 && bytes.count >= 4 ? Double(Float(bitPattern: UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24)) : nil
        case "ui8 ", "char": return size >= 1 && bytes.count >= 1 ? Double(bytes[0]) : nil
        case "ui16": return size >= 2 && bytes.count >= 2 ? Double(be16()) : nil
        case "ui32":
            guard size >= 4, bytes.count >= 4 else { return nil }
            let high: UInt32 = UInt32(bytes[0]) << 24
            let upper: UInt32 = UInt32(bytes[1]) << 16
            let lower: UInt32 = UInt32(bytes[2]) << 8
            let low: UInt32 = UInt32(bytes[3])
            let value: UInt32 = high | upper | lower | low
            return Double(value)
        case "si8 ": return size >= 1 && bytes.count >= 1 ? Double(Int8(bitPattern: bytes[0])) : nil
        case "si16": return size >= 2 && bytes.count >= 2 ? Double(Int16(bitPattern: be16())) : nil
        default:
            let t = Array(type)
            guard t.count == 4, size >= 2, bytes.count >= 2, let frac = Int(String(t[3]), radix: 16) else { return nil }
            return type.hasPrefix("sp") ? Double(Int16(bitPattern: be16())) / Double(1 << frac) : (type.hasPrefix("fp") ? Double(be16()) / Double(1 << frac) : nil)
        }
    }
}

final class SensorsReader {
    enum Detail: Equatable { case summary, full }
    private let smc = SMC()
    private var fanCount: Int?

    func read(_ detail: Detail = .full) -> SensorsSample {
        var s = SensorsSample()
        let hidTemps: [(name: String, value: Double)] = withUnsafeTemporaryAllocation(of: hid_sensor_t.self, capacity: 256) { buf in
            guard let base = buf.baseAddress else { return [] }
            let n = Int(hid_read_temperatures(detail == .summary ? 1 : 0, base, Int32(buf.count)))
            return (0..<n).compactMap { i in
                var item = buf[i]; guard item.value > 5, item.value < 130 else { return nil }
                return (withUnsafePointer(to: &item.name) { $0.withMemoryRebound(to: CChar.self, capacity: 128) { String(cString: $0) } }, item.value)
            }
        }
        func avg(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        func hid(_ needles: [String]) -> [Double] { hidTemps.filter { t in needles.contains { t.name.localizedCaseInsensitiveContains($0) } }.map(\.value) }
        func firstSMC(_ keys: [String]) -> Double? { keys.lazy.compactMap { self.smc.value($0) }.first { $0 > 5 && $0 < 130 } }

        s.cpu = avg(hid(["pACC MTR", "eACC MTR"])) ?? firstSMC(["TC0D", "TC0E", "TC0F", "TC0P", "TCAD"]) ?? hid(["PMU tdie"]).max()
        s.gpu = avg(hid(["GPU MTR"])) ?? firstSMC(["TG0D", "TG0P", "TGDD"])
        s.ssd = avg(hid(["NAND"])) ?? firstSMC(["TH0a", "TH0x", "TH0P"])
        s.battery = avg(hid(["gas gauge", "battery"])) ?? firstSMC(["TB0T", "TB1T"])
        if fanCount == nil { fanCount = Int(smc.value("FNum") ?? 0) }
        if let count = fanCount, count > 0 {
            s.fans = (0..<count).compactMap { i in
                smc.value("F\(i)Ac").map { FanReading(id: i, name: count == 2 ? (i == 0 ? "Left Fan" : "Right Fan") : (count == 1 ? "Fan" : "Fan \(i + 1)"), rpm: max(0, $0)) }
            }
        }
        if let p = smc.value("PSTR"), p.isFinite, p >= 0, p < 1000 { s.systemPower = p }
        return s
    }
}
