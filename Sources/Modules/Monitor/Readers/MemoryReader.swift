import Foundation
import Darwin

struct MemorySample: Equatable, Sendable {
    var total: UInt64 = 0
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var free: UInt64 = 0
    var swapUsed: UInt64 = 0
    var swapTotal: UInt64 = 0
    var pressureLevel: Int = 1           // 1 normal, 2 warning, 4 critical
    var pressure: Double = 0             // 0...1
    var pageIns: UInt64 = 0
    var pageOuts: UInt64 = 0
    var swapIns: UInt64 = 0
    var swapOuts: UInt64 = 0

    var used: UInt64 { app + wired + compressed }
    var usage: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }

    var pressureName: String {
        switch pressureLevel {
        case 4: return "Critical"
        case 2: return "Warning"
        default: return "Normal"
        }
    }
}

final class MemoryReader {
    private let total = UInt64(Sysctl.int("hw.memsize") ?? 0)
    private let pageSize: UInt64 = {
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        return UInt64(size)
    }()

    func read() -> MemorySample {
        var s = MemorySample()
        s.total = total

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if r == KERN_SUCCESS {
            let p = pageSize
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            s.app = (internalPages > purgeable ? internalPages - purgeable : 0) * p
            s.wired = UInt64(stats.wire_count) * p
            s.compressed = UInt64(stats.compressor_page_count) * p
            s.cached = (UInt64(stats.external_page_count) + purgeable) * p
            let usedPlusCache = s.used + s.cached
            s.free = total > usedPlusCache ? total - usedPlusCache : 0
            s.pageIns = UInt64(stats.pageins)
            s.pageOuts = UInt64(stats.pageouts)
            s.swapIns = UInt64(stats.swapins)
            s.swapOuts = UInt64(stats.swapouts)
        }

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            s.swapUsed = swap.xsu_used
            s.swapTotal = swap.xsu_total
        }

        s.pressureLevel = Int(Sysctl.int("kern.memorystatus_vm_pressure_level") ?? 1)
        if let level = Sysctl.int("kern.memorystatus_level") {
            s.pressure = max(0, min(1, Double(100 - level) / 100))
        }
        return s
    }
}
