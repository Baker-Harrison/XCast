import Darwin
import Foundation
import IOKit

struct CPUSample: Equatable, Sendable {
    var user = 0.0, system = 0.0, nice = 0.0, loadAverage: [Double] = [0, 0, 0]
    var total: Double { min(1, user + system + nice) }
}

final class CPUReader {
    private var previous: (UInt32, UInt32, UInt32, UInt32)?

    func read() -> CPUSample {
        var sample = CPUSample(), info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) } } == KERN_SUCCESS
        if ok {
            let cur = (info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3)
            if let prev = previous {
                let u = Double(cur.0 &- prev.0), s = Double(cur.1 &- prev.1), i = Double(cur.2 &- prev.2), n = Double(cur.3 &- prev.3), all = u + s + i + n
                if all > 0 { sample.user = u / all; sample.system = s / all; sample.nice = n / all }
            }
            previous = cur
        }
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { sample.loadAverage = loads }
        return sample
    }
}

struct GPUSample: Equatable, Sendable {
    var name = "GPU", utilization = 0.0, renderer: Double? = nil, memoryUsed: UInt64? = nil, coreCount: Int? = nil
}

final class GPUReader {
    private var name = "GPU"
    func read() -> GPUSample {
        var best: GPUSample?
        IOKitUtil.forEach(matching: "IOAccelerator") { service in
            guard best == nil, let stats = IOKitUtil.property(service, "PerformanceStatistics") as? [String: Any] else { return }
            if name == "GPU", let model = IOKitUtil.property(service, "model") as? String { name = model }
            let util = stats.double("Device Utilization %") ?? stats.double("GPU Activity(%)") ?? 0
            best = GPUSample(name: name, utilization: max(0, min(1, util / 100)), renderer: stats.double("Renderer Utilization %").map { $0 / 100 },
                             memoryUsed: stats.uint64("In use system memory") ?? stats.uint64("vramUsedBytes"),
                             coreCount: (IOKitUtil.property(service, "gpu-core-count") as? NSNumber)?.intValue)
        }
        return best ?? GPUSample(name: name)
    }
}

struct MemorySample: Equatable, Sendable {
    var total: UInt64 = 0, app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0, cached: UInt64 = 0, free: UInt64 = 0, swapUsed: UInt64 = 0, pressureLevel = 1
    var used: UInt64 { app + wired + compressed }
    var usage: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
    var pressureName: String { pressureLevel == 4 ? "Critical" : (pressureLevel == 2 ? "Warning" : "Normal") }
}

final class MemoryReader {
    private let total = UInt64(Sysctl.int("hw.memsize") ?? 0)
    private let pageSize: UInt64 = { var size: vm_size_t = 0; host_page_size(mach_host_self(), &size); return UInt64(size) }()

    func read() -> MemorySample {
        var s = MemorySample(total: total), stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &stats) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) } } == KERN_SUCCESS
        if ok {
            let p = pageSize, internalPages = UInt64(stats.internal_page_count), purgeable = UInt64(stats.purgeable_count)
            s.app = (internalPages > purgeable ? internalPages - purgeable : 0) * p
            s.wired = UInt64(stats.wire_count) * p; s.compressed = UInt64(stats.compressor_page_count) * p
            s.cached = (UInt64(stats.external_page_count) + purgeable) * p
            s.free = total > s.used + s.cached ? total - s.used - s.cached : 0
        }
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { s.swapUsed = swap.xsu_used }
        s.pressureLevel = Int(Sysctl.int("kern.memorystatus_vm_pressure_level") ?? 1)
        return s
    }
}
