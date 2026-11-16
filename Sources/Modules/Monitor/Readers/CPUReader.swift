import Foundation
import Darwin

enum CoreKind: Equatable, Sendable {
    case performance, efficiency, unknown
    var short: String {
        switch self {
        case .performance: return "P"
        case .efficiency: return "E"
        case .unknown: return ""
        }
    }
}

struct CPUSample: Equatable, Sendable {
    var user = 0.0
    var system = 0.0
    var nice = 0.0
    var cores: [Double] = []
    var coreKinds: [CoreKind] = []
    var loadAverage: [Double] = [0, 0, 0]
    var uptime: TimeInterval = 0
    var total: Double { min(1, user + system + nice) }
    var idle: Double { max(0, 1 - total) }
}

enum ChipInfo {
    static let modelName = Sysctl.string("machdep.cpu.brand_string") ?? "CPU"
    static let physicalCores = Int(Sysctl.int("hw.physicalcpu") ?? Sysctl.int("hw.logicalcpu") ?? 0)
}

final class CPUReader {
    /// Flat ticks: user, system, idle, nice per core. Swapped each sample so nothing is copied.
    private var previousFlat: [UInt32] = []
    private var currentFlat: [UInt32] = []
    /// `kern.boottime` doesn't change. Cached so the steady-state read skips that sysctl.
    private let bootTime: Double
    let coreKinds: [CoreKind]
    let modelName: String
    let physicalCores: Int
    let logicalCores: Int

    init() {
        let logical = Int(Sysctl.int("hw.logicalcpu") ?? 0)
        let p = Int(Sysctl.int("hw.perflevel0.logicalcpu") ?? 0)
        let e = Int(Sysctl.int("hw.perflevel1.logicalcpu") ?? 0)
        if p > 0, e > 0, p + e == logical {
            // Apple Silicon enumerates the efficiency cluster first.
            coreKinds = Array(repeating: .efficiency, count: e) + Array(repeating: .performance, count: p)
        } else {
            coreKinds = Array(repeating: .unknown, count: logical)
        }
        logicalCores = logical
        physicalCores = Int(Sysctl.int("hw.physicalcpu") ?? Int64(logical))
        modelName = Sysctl.string("machdep.cpu.brand_string") ?? "CPU"
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 {
            bootTime = Double(tv.tv_sec)
        } else {
            bootTime = 0
        }
    }

    func read() -> CPUSample {
        var sample = CPUSample()
        sample.coreKinds = coreKinds

        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        if host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info {
            defer {
                vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                              vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
            }
            let n = Int(count)
            currentFlat.removeAll(keepingCapacity: true)
            if currentFlat.capacity < n * 4 { currentFlat.reserveCapacity(n * 4) }
            for i in 0..<n {
                let b = Int(CPU_STATE_MAX) * i
                currentFlat.append(UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]))
                currentFlat.append(UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]))
                currentFlat.append(UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]))
                currentFlat.append(UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))
            }
            if previousFlat.count == currentFlat.count, !previousFlat.isEmpty {
                var tUser = 0.0, tSys = 0.0, tNice = 0.0, tAll = 0.0
                for i in 0..<n {
                    let b = i * 4
                    let user = Double(currentFlat[b] &- previousFlat[b])
                    let sys = Double(currentFlat[b + 1] &- previousFlat[b + 1])
                    let idle = Double(currentFlat[b + 2] &- previousFlat[b + 2])
                    let nice = Double(currentFlat[b + 3] &- previousFlat[b + 3])
                    let all = user + sys + idle + nice
                    sample.cores.append(all > 0 ? (user + sys + nice) / all : 0)
                    tUser += user; tSys += sys; tNice += nice; tAll += all
                }
                if tAll > 0 {
                    sample.user = tUser / tAll
                    sample.system = tSys / tAll
                    sample.nice = tNice / tAll
                }
            } else {
                sample.cores = Array(repeating: 0, count: n)
            }
            swap(&previousFlat, &currentFlat)
        }
        if sample.coreKinds.count != sample.cores.count {
            sample.coreKinds = Array(repeating: .unknown, count: sample.cores.count)
        }

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { sample.loadAverage = loads }

        if bootTime > 0 {
            sample.uptime = Date().timeIntervalSince1970 - bootTime
        }
        return sample
    }
}
