import Foundation
import Darwin

struct CPUSample: Equatable, Sendable {
    var user = 0.0
    var system = 0.0
    var nice = 0.0
    var loadAverage: [Double] = [0, 0, 0]
    var total: Double { min(1, user + system + nice) }
    var idle: Double { max(0, 1 - total) }
}

final class CPUReader {
    private var previous: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?

    func read() -> CPUSample {
        var sample = CPUSample()
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if r == KERN_SUCCESS {
            let current = (
                user: info.cpu_ticks.0,
                system: info.cpu_ticks.1,
                idle: info.cpu_ticks.2,
                nice: info.cpu_ticks.3
            )
            if let prev = previous {
                let u = Double(current.user &- prev.user)
                let s = Double(current.system &- prev.system)
                let i = Double(current.idle &- prev.idle)
                let n = Double(current.nice &- prev.nice)
                let all = u + s + i + n
                if all > 0 {
                    sample.user = u / all
                    sample.system = s / all
                    sample.nice = n / all
                }
            }
            previous = current
        }

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { sample.loadAverage = loads }
        return sample
    }
}
