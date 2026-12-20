import Foundation
import IOKit
import IOKit.ps

struct VolumeInfo: Identifiable, Equatable, Sendable {
    let path: String, name: String, total: UInt64, available: UInt64, isInternal: Bool, isEjectable: Bool, isRoot: Bool
    var id: String { path }
    var used: UInt64 { total > available ? total - available : 0 }
    var usage: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct DiskSample: Equatable, Sendable {
    var volumes: [VolumeInfo] = [], readRate = 0.0, writeRate = 0.0
    func volume(for path: String?) -> VolumeInfo? {
        if let path, let v = volumes.first(where: { $0.path == path }) { return v }
        return volumes.first(where: { $0.isRoot }) ?? volumes.first
    }
}

final class DiskReader {
    private var previous: (read: UInt64, write: UInt64, time: Date)?, cachedVolumes: [VolumeInfo] = [], lastVolumeScan = Date.distantPast
    func invalidateVolumes() { lastVolumeScan = .distantPast }

    func read() -> DiskSample {
        if Date().timeIntervalSince(lastVolumeScan) > 5 { cachedVolumes = scanVolumes(); lastVolumeScan = Date() }
        var s = DiskSample(volumes: cachedVolumes), r: UInt64 = 0, w: UInt64 = 0
        IOKitUtil.forEach(matching: "IOBlockStorageDriver") {
            guard let stats = IOKitUtil.property($0, "Statistics") as? [String: Any] else { return }
            r += stats.uint64("Bytes (Read)") ?? 0; w += stats.uint64("Bytes (Write)") ?? 0
        }
        let now = Date()
        if let p = previous, now.timeIntervalSince(p.time) > 0 {
            let dt = now.timeIntervalSince(p.time)
            s.readRate = r >= p.read ? Double(r - p.read) / dt : 0; s.writeRate = w >= p.write ? Double(w - p.write) / dt : 0
        }
        previous = (r, w, now)
        return s
    }

    private func scanVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url -> VolumeInfo? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable != false else { return nil }
            let total = UInt64(v.volumeTotalCapacity ?? 0); guard total > 0 else { return nil }
            let avail = v.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) } ?? UInt64(v.volumeAvailableCapacity ?? 0)
            return VolumeInfo(path: url.path, name: v.volumeName ?? url.lastPathComponent, total: total, available: min(avail, total),
                              isInternal: v.volumeIsInternal ?? false, isEjectable: (v.volumeIsEjectable ?? false) || (v.volumeIsRemovable ?? false) || !(v.volumeIsInternal ?? true),
                              isRoot: v.volumeIsRootFileSystem ?? (url.path == "/"))
        }.sorted { $0.isRoot != $1.isRoot ? $0.isRoot : ($0.isInternal != $1.isInternal ? $0.isInternal : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending) }
    }
}

struct PeripheralBattery: Identifiable, Equatable, Sendable { let name: String, percent: Int; var id: String { name } }

struct BatterySample: Equatable, Sendable {
    var present = false, percent = 0.0, isCharging = false, isPluggedIn = false, isCharged = false, lowPowerMode = false
    var timeToEmpty: Int?, timeToFull: Int?, cycleCount: Int?, adapterWatts: Int?
    var health: Double?, voltage: Double?, amperage: Double?, condition: String?, peripherals: [PeripheralBattery] = []
    var power: Double? { voltage.flatMap { v in amperage.map { v * $0 / 1000 } } }
    var stateText: String { isCharged || (isPluggedIn && !isCharging && percent >= 0.99) ? "Fully Charged" : (isCharging ? "Charging" : (isPluggedIn ? "Not Charging" : "On Battery")) }
    var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        return percent < 0.13 ? "battery.0percent" : (percent < 0.38 ? "battery.25percent" : (percent < 0.63 ? "battery.50percent" : (percent < 0.88 ? "battery.75percent" : "battery.100percent")))
    }
}

final class BatteryReader {
    enum Detail: Equatable { case basic, full }
    private var lastPeripheralScan = Date.distantPast, peripherals: [PeripheralBattery] = []
    static let hasBattery: Bool = internalBatteryDescription() != nil

    private static func internalBatteryDescription() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }.first { $0["Type"] as? String == "InternalBattery" }
    }

    func read(_ detail: Detail = .full) -> BatterySample {
        var s = BatterySample(lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        if let d = Self.internalBatteryDescription() {
            s.present = true
            let cur = d.double("Current Capacity") ?? 0, mx = d.double("Max Capacity") ?? 100
            s.percent = mx > 0 ? min(1, cur / mx) : 0; s.isCharging = d["Is Charging"] as? Bool ?? false
            s.isCharged = d["Is Charged"] as? Bool ?? false; s.isPluggedIn = d["Power Source State"] as? String == "AC Power"
            if let t = d.int("Time to Empty"), t > 0 { s.timeToEmpty = t }
            if let t = d.int("Time to Full Charge"), t > 0 { s.timeToFull = t }
            s.condition = d["BatteryHealth"] as? String
        }
        guard detail == .full else { return s }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if var p = IOKitUtil.properties(service) {
                if let nested = p["BatteryData"] as? [String: Any] { p.merge(nested) { top, _ in top } }
                s.present = true; s.cycleCount = p.int("CycleCount")
                let maxCap = p.int("NominalChargeCapacity") ?? p.int("AppleRawMaxCapacity") ?? p.int("MaxCapacity").flatMap { $0 > 100 ? $0 : nil }
                if let design = p.int("DesignCapacity"), design > 0, let m = maxCap { s.health = min(1, Double(m) / Double(design)) }
                if let v = p.double("Voltage") { s.voltage = v / 1000 }
                if let a = (p["InstantAmperage"] ?? p["Amperage"]) as? NSNumber { s.amperage = Double(Int16(truncatingIfNeeded: a.int64Value)) }
                if let adapter = p["AdapterDetails"] as? [String: Any] { s.adapterWatts = adapter.int("Watts") }
                if let ext = p["ExternalConnected"] as? Bool { s.isPluggedIn = s.isPluggedIn || ext }
            }
        }
        if !s.isPluggedIn { s.adapterWatts = nil }
        if Date().timeIntervalSince(lastPeripheralScan) > 60 { lastPeripheralScan = Date(); peripherals = Self.readPeripherals() }
        s.peripherals = peripherals
        return s
    }

    private static func readPeripherals() -> [PeripheralBattery] {
        var seen = Set<String>(), result: [PeripheralBattery] = []
        for cls in ["AppleDeviceManagementHIDEventService", "IOHIDDevice"] {
            IOKitUtil.forEach(matching: cls) {
                guard let pct = (IOKitUtil.property($0, "BatteryPercent") as? NSNumber)?.intValue,
                      let name = IOKitUtil.property($0, "Product") as? String, seen.insert(name).inserted else { return }
                result.append(PeripheralBattery(name: name, percent: pct))
            }
        }
        return result.sorted { $0.name < $1.name }
    }
}
