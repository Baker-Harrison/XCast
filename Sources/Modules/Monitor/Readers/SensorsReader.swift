import Foundation
import CMonitor

enum SensorSource: String, Sendable { case hid = "HID", smc = "SMC" }

struct SensorReading: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let value: Double
    let source: SensorSource
}

struct FanReading: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let rpm: Double
    let min: Double
    let max: Double
    var fraction: Double { max > min ? Swift.max(0, Swift.min(1, (rpm - min) / (max - min))) : 0 }
}

struct SensorsSample: Equatable, Sendable {
    var temperatures: [SensorReading] = []
    var fans: [FanReading] = []
    var voltages: [SensorReading] = []
    var currents: [SensorReading] = []
    var power: [SensorReading] = []
    var cpu: Double?
    var gpu: Double?
    var ssd: Double?
    var battery: Double?
    var systemPower: Double?
}

final class SensorsReader {
    private let smc = SMC()
    private var temperatureKeys: [String]?
    private var buffer = [hid_sensor_t](repeating: hid_sensor_t(), count: 256)

    /// Well-known SMC keys (mostly Intel Macs) with friendly names.
    private static let knownTemps: [String: String] = [
        "TC0P": "CPU Proximity", "TC0D": "CPU Die", "TC0E": "CPU Die (PECI)", "TC0F": "CPU Die (Filtered)",
        "TCAD": "CPU Package", "TCXC": "CPU PECI", "TC1C": "CPU Core 1", "TC2C": "CPU Core 2",
        "TC3C": "CPU Core 3", "TC4C": "CPU Core 4", "TG0P": "GPU Proximity", "TG0D": "GPU Die",
        "TGDD": "GPU Die", "TB0T": "Battery", "TB1T": "Battery 1", "TB2T": "Battery 2",
        "TH0P": "SSD Proximity", "TH0a": "SSD", "TH0x": "SSD", "Tm0P": "Mainboard", "TM0P": "Memory Proximity",
        "TPCD": "Platform Controller", "Ts0P": "Palm Rest", "Ts1P": "Palm Rest 2", "TA0P": "Ambient",
        "TW0P": "Airport Proximity", "TaLC": "Airflow Left", "TaRC": "Airflow Right",
    ]

    private static let powerKeys: [(String, String)] = [
        ("PSTR", "System Total"), ("PDTR", "Power Adapter"), ("PPBR", "Battery"),
        ("PCPC", "CPU Package"), ("PCPT", "CPU Total"), ("PC0C", "CPU Core"),
        ("PCPG", "GPU"), ("PG0R", "GPU Rail"), ("PMVC", "Memory"),
    ]

    /// `.summary` reads just what the headline numbers need (CPU/GPU/SSD/battery temps,
    /// fan speed, system power). `.full` reads every sensor for the Sensors page.
    enum Detail: Equatable { case summary, full }

    /// HID sensor names that feed the summary values.
    private static let summaryNeedles = ["pACC MTR", "eACC MTR", "GPU MTR", "NAND", "gas gauge", "PMU tdie"]
    private var fanLimits: [Int: (min: Double, max: Double)] = [:]
    private var fanCount: Int?
    private var hasHIDTemps: Bool?
    private var coreTempKeys: [String]?
    private static let coreTempPrefixes = ["Tp0", "Tp1", "Te0", "Tg0", "Tg1"]

    func read(_ detail: Detail = .full) -> SensorsSample {
        var s = SensorsSample()
        let full = detail == .full

        // --- HID (Apple Silicon) ---
        let hidTemps = readHID(HID_KIND_TEMPERATURE, needles: full ? nil : Self.summaryNeedles)
            .filter { $0.value > 5 && $0.value < 130 }
        if hasHIDTemps == nil || full { hasHIDTemps = !hidTemps.isEmpty }
        let hidVolts = full ? readHID(HID_KIND_VOLTAGE) : []
        let hidAmps = full ? readHID(HID_KIND_CURRENT) : []

        // --- SMC temperatures (full sweep only on the Sensors page, or on Macs without HID sensors) ---
        let sweepSMC = full || hasHIDTemps == false
        if sweepSMC && temperatureKeys == nil {
            temperatureKeys = smc.keys.filter { key in
                guard key.hasPrefix("T"), let v = smc.value(key) else { return false }
                return v > 5 && v < 130
            }
        }
        var smcTemps: [SensorReading] = []
        // Summary mode still needs the few SMC keys that carry CPU/GPU die temps on Apple Silicon.
        if !sweepSMC && coreTempKeys == nil {
            coreTempKeys = smc.keys.filter { k in Self.coreTempPrefixes.contains { k.hasPrefix($0) } }
        }
        for key in sweepSMC ? (temperatureKeys ?? []) : (coreTempKeys ?? []) {
            guard let v = smc.value(key), v > 5, v < 130 else { continue }
            smcTemps.append(SensorReading(id: "smc.\(key)", name: Self.knownTemps[key] ?? key, value: v, source: .smc))
        }

        // On Apple Silicon the HID hub already names every sensor; only add SMC keys we can label.
        let listedSMC = hidTemps.isEmpty ? smcTemps : smcTemps.filter { Self.knownTemps[String($0.id.dropFirst(4))] != nil }
        s.temperatures = hidTemps.sorted { $0.name < $1.name } + listedSMC.sorted { a, b in
            let ak = Self.knownTemps[String(a.id.dropFirst(4))] != nil
            let bk = Self.knownTemps[String(b.id.dropFirst(4))] != nil
            if ak != bk { return ak }
            return a.name < b.name
        }
        s.voltages = hidVolts.filter { $0.value > 0 && $0.value < 30 }
        s.currents = hidAmps.filter { $0.value >= 0 && $0.value < 50 }

        // --- Summaries ---
        func avg(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        func hid(_ needles: [String]) -> [Double] {
            hidTemps.filter { t in needles.contains { t.name.localizedCaseInsensitiveContains($0) } }.map(\.value)
        }
        let useSMC = hidTemps.isEmpty
        func smcKeys(_ keys: [String]) -> [Double] {
            useSMC ? keys.compactMap { smc.value($0) }.filter { $0 > 5 && $0 < 130 } : []
        }
        func smcPrefixed(_ prefixes: [String]) -> [Double] {
            smcTemps.filter { r in prefixes.contains { r.id.hasPrefix("smc." + $0) } }.map(\.value)
        }

        s.cpu = avg(hid(["pACC MTR", "eACC MTR"]))
            ?? smcKeys(["TC0D", "TC0E", "TC0F", "TC0P", "TCAD"]).first
            ?? avg(smcPrefixed(["Tp0", "Tp1", "Te0"]))
            ?? hid(["PMU tdie"]).max()
        s.gpu = avg(hid(["GPU MTR"]))
            ?? smcKeys(["TG0D", "TG0P", "TGDD"]).first
            ?? avg(smcPrefixed(["Tg0", "Tg1"]))
        s.ssd = avg(hid(["NAND"])) ?? smcKeys(["TH0a", "TH0x", "TH0P"]).first
        s.battery = avg(hid(["gas gauge", "battery"])) ?? smcKeys(["TB0T", "TB1T"]).first

        // --- Fans (count and limits are constant, so cache them) ---
        if fanCount == nil { fanCount = Int(smc.value("FNum") ?? 0) }
        if let count = fanCount, count > 0 {
            for i in 0..<count {
                guard let rpm = smc.value("F\(i)Ac") else { continue }
                if fanLimits[i] == nil {
                    fanLimits[i] = (smc.value("F\(i)Mn") ?? 0, smc.value("F\(i)Mx") ?? 6000)
                }
                let mn = fanLimits[i]!.min
                let mx = max(fanLimits[i]!.max, rpm)
                let name: String
                if Int(count) == 2 { name = i == 0 ? "Left Fan" : "Right Fan" }
                else if Int(count) == 1 { name = "Fan" }
                else { name = "Fan \(i + 1)" }
                s.fans.append(FanReading(id: i, name: name, rpm: max(0, rpm), min: mn, max: mx))
            }
        }

        // --- Power ---
        for (key, name) in full ? Self.powerKeys : Array(Self.powerKeys.prefix(1)) {
            if let v = smc.value(key), v.isFinite, v >= 0, v < 1000 {
                s.power.append(SensorReading(id: "smc.\(key)", name: name, value: v, source: .smc))
            }
        }
        s.systemPower = s.power.first { $0.id == "smc.PSTR" }?.value
        return s
    }

    private func readHID(_ kind: Int, needles: [String]? = nil) -> [SensorReading] {
        let n: Int
        if let needles {
            let cStrings = needles.map { strdup($0) }
            defer { cStrings.forEach { free($0) } }
            let ptrs = cStrings.map { UnsafePointer<CChar>($0) }
            n = ptrs.withUnsafeBufferPointer { bp in
                Int(hid_read_sensors_matching(Int32(kind), bp.baseAddress, Int32(needles.count), &buffer, Int32(buffer.count)))
            }
        } else {
            n = Int(hid_read_sensors(Int32(kind), &buffer, Int32(buffer.count)))
        }
        var counts: [String: Int] = [:]
        var result: [SensorReading] = []
        for i in 0..<n {
            var item = buffer[i]
            let name = withUnsafePointer(to: &item.name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 128) { String(cString: $0) }
            }
            let c = (counts[name] ?? 0) + 1
            counts[name] = c
            let display = c > 1 ? "\(name) #\(c)" : name
            result.append(SensorReading(id: "hid.\(kind).\(display)", name: display, value: item.value, source: .hid))
        }
        return result
    }
}
