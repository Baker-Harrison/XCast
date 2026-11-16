import Foundation
import IOKit

struct GPUSample: Equatable, Sendable {
    var name = "GPU"
    var utilization: Double = 0       // 0...1
    var renderer: Double? = nil
    var tiler: Double? = nil
    var memoryUsed: UInt64? = nil
    var memoryAllocated: UInt64? = nil
    var coreCount: Int? = nil
}

final class GPUReader {
    private var name = "GPU"

    func read() -> GPUSample {
        var best: GPUSample?
        IOKitUtil.forEach(matching: "IOAccelerator") { service in
            guard best == nil,
                  let stats = IOKitUtil.property(service, "PerformanceStatistics") as? [String: Any] else { return }
            if name == "GPU", let model = IOKitUtil.property(service, "model") as? String { name = model }
            var s = GPUSample(name: name)
            let util = stats.double("Device Utilization %") ?? stats.double("GPU Activity(%)") ?? 0
            s.utilization = max(0, min(1, util / 100))
            s.renderer = stats.double("Renderer Utilization %").map { $0 / 100 }
            s.tiler = stats.double("Tiler Utilization %").map { $0 / 100 }
            s.memoryUsed = stats.uint64("In use system memory") ?? stats.uint64("vramUsedBytes")
            s.memoryAllocated = stats.uint64("Alloc system memory")
            s.coreCount = (IOKitUtil.property(service, "gpu-core-count") as? NSNumber)?.intValue
            best = s
        }
        return best ?? GPUSample(name: name)
    }
}
