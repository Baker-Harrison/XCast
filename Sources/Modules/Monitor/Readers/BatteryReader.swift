import Foundation
import IOKit
import IOKit.ps

struct PeripheralBattery: Identifiable, Equatable, Sendable {
    let name: String
    let percent: Int
    var id: String { name }
}

struct BatterySample: Equatable, Sendable {
    var present = false
    var percent: Double = 0          // 0...1
    var isCharging = false
    var isPluggedIn = false
    var isCharged = false
    var timeToEmpty: Int?            // minutes
    var timeToFull: Int?
    var cycleCount: Int?
    var designCapacity: Int?         // mAh
    var maxCapacity: Int?
    var currentCapacity: Int?
    var health: Double?              // 0...1
    var condition: String?
    var temperature: Double?         // °C
    var voltage: Double?             // V
    var amperage: Double?            // mA (negative = discharging)
    var adapterWatts: Int?
    var adapterName: String?
    var lowPowerMode = false
    var peripherals: [PeripheralBattery] = []

    var power: Double? {
        guard let v = voltage, let a = amperage else { return nil }
        return v * a / 1000
    }

    var stateText: String {
        if isCharged || (isPluggedIn && !isCharging && percent >= 0.99) { return "Fully Charged" }
        if isCharging { return "Charging" }
        if isPluggedIn { return "Not Charging" }
        return "On Battery"
    }

    var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        switch percent {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

final class BatteryReader {
    /// `.basic` = IOPowerSources only (cheap); `.full` adds the AppleSmartBattery registry and peripherals.
    enum Detail: Equatable { case basic, full }

    static let hasBattery: Bool = {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return list.contains { ps in
            let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any]
            return d?["Type"] as? String == "InternalBattery"
        }
    }()

    private var lastPeripheralScan = Date.distantPast
    private var peripherals: [PeripheralBattery] = []

    func read(_ detail: Detail = .full) -> BatterySample {
        var s = BatterySample()
        s.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                      d["Type"] as? String == "InternalBattery" else { continue }
                s.present = true
                let cur = d.double("Current Capacity") ?? 0
                let mx = d.double("Max Capacity") ?? 100
                s.percent = mx > 0 ? min(1, cur / mx) : 0
                s.isCharging = d["Is Charging"] as? Bool ?? false
                s.isCharged = d["Is Charged"] as? Bool ?? false
                s.isPluggedIn = d["Power Source State"] as? String == "AC Power"
                if let t = d.int("Time to Empty"), t > 0 { s.timeToEmpty = t }
                if let t = d.int("Time to Full Charge"), t > 0 { s.timeToFull = t }
                s.condition = d["BatteryHealth"] as? String
            }
        }

        guard detail == .full else { return s }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("AppleSmartBattery"))
        if service != 0, var p = IOKitUtil.properties(service) {
            // Newer macOS nests capacity details in "BatteryData"; top-level keys win.
            if let nested = p["BatteryData"] as? [String: Any] {
                p.merge(nested) { top, _ in top }
            }
            s.present = true
            s.cycleCount = p.int("CycleCount")
            s.designCapacity = p.int("DesignCapacity")
            let rawMax = p.int("NominalChargeCapacity") ?? p.int("AppleRawMaxCapacity")
            let maxCap = p.int("MaxCapacity")
            s.maxCapacity = rawMax ?? ((maxCap ?? 0) > 100 ? maxCap : nil)
            s.currentCapacity = p.int("AppleRawCurrentCapacity") ?? p.int("CurrentCapacity").flatMap { $0 > 100 ? $0 : nil }
            if let design = s.designCapacity, design > 0, let m = s.maxCapacity {
                s.health = min(1.0, Double(m) / Double(design))
            }
            if let t = p.double("Temperature") ?? p.double("VirtualTemperature"), t > 0 { s.temperature = t / 100 }
            if let v = p.double("Voltage") { s.voltage = v / 1000 }
            if let a = (p["InstantAmperage"] as? NSNumber) ?? (p["Amperage"] as? NSNumber) {
                s.amperage = Double(Int16(truncatingIfNeeded: a.int64Value))
            }
            if let adapter = p["AdapterDetails"] as? [String: Any] {
                s.adapterWatts = adapter.int("Watts")
                s.adapterName = adapter["Name"] as? String ?? adapter["Description"] as? String
            }
            if let ext = p["ExternalConnected"] as? Bool { s.isPluggedIn = s.isPluggedIn || ext }
        }
        if service != 0 { IOObjectRelease(service) }

        if !s.isPluggedIn { s.adapterWatts = nil; s.adapterName = nil }

        if Date().timeIntervalSince(lastPeripheralScan) > 60 {
            lastPeripheralScan = Date()
            peripherals = Self.readPeripherals()
        }
        s.peripherals = peripherals
        return s
    }

    /// Bluetooth keyboards, mice, trackpads, etc. that report a battery level.
    private static func readPeripherals() -> [PeripheralBattery] {
        var seen = Set<String>()
        var result: [PeripheralBattery] = []
        for cls in ["AppleDeviceManagementHIDEventService", "IOHIDDevice"] {
            IOKitUtil.forEach(matching: cls) { service in
                guard let pct = (IOKitUtil.property(service, "BatteryPercent") as? NSNumber)?.intValue,
                      let name = IOKitUtil.property(service, "Product") as? String,
                      seen.insert(name).inserted else { return }
                result.append(PeripheralBattery(name: name, percent: pct))
            }
        }
        return result.sorted { $0.name < $1.name }
    }
}
