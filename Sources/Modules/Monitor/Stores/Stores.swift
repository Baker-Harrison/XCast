import Foundation
import Combine

final class CPUStore: ObservableObject {
    @Published var sample = CPUSample()
    @Published var user = History()
    @Published var system = History()
    @Published var total = History()
    @Published var processes: [ProcessRow] = []
    let reader = CPUReader()
}

final class GPUStore: ObservableObject {
    @Published var sample = GPUSample()
    @Published var history = History()
}

final class MemoryStore: ObservableObject {
    @Published var sample = MemorySample()
    @Published var usage = History()
    @Published var pressure = History()
    @Published var processes: [ProcessRow] = []
}

final class DiskStore: ObservableObject {
    @Published var sample = DiskSample()
    @Published var read = History()
    @Published var write = History()
}

final class NetworkStore: ObservableObject {
    @Published var sample = NetworkSample()
    @Published var download = History()
    @Published var upload = History()
    @Published var publicIP: String?
    @Published var latency: Double?
    @Published var latencyHistory = History(capacity: 40)
    @Published var processes: [NetProcessRow] = []
    @Published var sessionIn: UInt64 = 0
    @Published var sessionOut: UInt64 = 0

    private var lastPublicFetch = Date.distantPast
    private var lastPublicKey = ""
    private var fetching = false

    func refreshPublicIP(force: Bool = false) {
        guard AppSettings.shared.config.network.fetchPublicIP else { publicIP = nil; return }
        let key = (sample.primary ?? "") + (sample.primaryInterface?.ipv4.first ?? "")
        let stale = Date().timeIntervalSince(lastPublicFetch) > 900
        guard force || stale || key != lastPublicKey, !fetching, sample.primary != nil else { return }
        fetching = true
        lastPublicKey = key
        lastPublicFetch = Date()
        Task {
            var ip: String?
            if let url = URL(string: "https://api.ipify.org"),
               let (data, _) = try? await URLSession.shared.data(from: url),
               let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty, s.count < 64 {
                ip = s
            }
            let result = ip
            await MainActor.run {
                self.publicIP = result
                self.fetching = false
            }
        }
    }
}

final class SensorsStore: ObservableObject {
    @Published var sample = SensorsSample()
    @Published var cpuHistory = History()
    @Published var gpuHistory = History()
}

final class BatteryStore: ObservableObject {
    @Published var sample = BatterySample()
    @Published var history = History(capacity: 180)
}
