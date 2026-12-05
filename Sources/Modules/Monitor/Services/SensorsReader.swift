import Foundation
import CMonitor

struct FanReading: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let rpm: Double
}

struct SensorsSample: Equatable, Sendable {
    var fans: [FanReading] = []
    var cpu: Double?
    var gpu: Double?
    var ssd: Double?
    var battery: Double?
    var systemPower: Double?
}

final class SensorsReader {
    enum Detail: Equatable { case summary, full }

    private let smc = SMC()
    private static let hidBufferCapacity = 256
    private var fanCount: Int?

    func read(_ detail: Detail = .full) -> SensorsSample {
        var s = SensorsSample()
        let hidTemps = readHIDTemperatures(summaryOnly: detail == .summary)

        func avg(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        func hid(_ needles: [String]) -> [Double] {
            hidTemps.filter { t in needles.contains { t.name.localizedCaseInsensitiveContains($0) } }.map(\.value)
        }
        func firstSMC(_ keys: [String]) -> Double? {
            for key in keys {
                if let v = smc.value(key), v > 5, v < 130 { return v }
            }
            return nil
        }

        s.cpu = avg(hid(["pACC MTR", "eACC MTR"]))
            ?? firstSMC(["TC0D", "TC0E", "TC0F", "TC0P", "TCAD"])
            ?? hid(["PMU tdie"]).max()
        s.gpu = avg(hid(["GPU MTR"])) ?? firstSMC(["TG0D", "TG0P", "TGDD"])
        s.ssd = avg(hid(["NAND"])) ?? firstSMC(["TH0a", "TH0x", "TH0P"])
        s.battery = avg(hid(["gas gauge", "battery"])) ?? firstSMC(["TB0T", "TB1T"])

        if fanCount == nil { fanCount = Int(smc.value("FNum") ?? 0) }
        if let count = fanCount, count > 0 {
            for i in 0..<count {
                guard let rpm = smc.value("F\(i)Ac") else { continue }
                let name = count == 2 ? (i == 0 ? "Left Fan" : "Right Fan") : (count == 1 ? "Fan" : "Fan \(i + 1)")
                s.fans.append(FanReading(id: i, name: name, rpm: max(0, rpm)))
            }
        }

        if let p = smc.value("PSTR"), p.isFinite, p >= 0, p < 1000 {
            s.systemPower = p
        }
        return s
    }

    private func readHIDTemperatures(summaryOnly: Bool) -> [(name: String, value: Double)] {
        withUnsafeTemporaryAllocation(of: hid_sensor_t.self, capacity: Self.hidBufferCapacity) { buffer in
            guard let base = buffer.baseAddress else { return [] }
            let n = Int(hid_read_temperatures(summaryOnly ? 1 : 0, base, Int32(buffer.count)))
            var result: [(name: String, value: Double)] = []
            result.reserveCapacity(n)
            for i in 0..<n {
                var item = buffer[i]
                guard item.value > 5, item.value < 130 else { continue }
                let name = withUnsafePointer(to: &item.name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 128) { String(cString: $0) }
                }
                result.append((name, item.value))
            }
            return result
        }
    }
}
