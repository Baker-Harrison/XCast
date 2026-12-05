import Combine
import Foundation
import XCastKit

@MainActor
final class CPUStore: ObservableObject {
    @Published var sample = CPUSample()
    @Published var user = History()
    @Published var system = History()
    @Published var total = History()
    @Published var processes: [ProcessRow] = []
}

@MainActor
final class GPUStore: ObservableObject {
    @Published var sample = GPUSample()
    @Published var history = History()
}

@MainActor
final class MemoryStore: ObservableObject {
    @Published var sample = MemorySample()
    @Published var processes: [ProcessRow] = []
}

@MainActor
final class DiskStore: ObservableObject {
    @Published var sample = DiskSample()
}

@MainActor
final class NetworkStore: ObservableObject {
    private let settings: MonitorConfig

    init(settings: MonitorConfig) {
        self.settings = settings
    }

    @Published var sample = NetworkSample()
    @Published var download = History()
    @Published var upload = History()
    @Published var publicIP: String?
    @Published var latency: Double?
    @Published var processes: [NetProcessRow] = []

    private var lastPublicFetch = Date.distantPast
    private var lastPublicKey = ""
    private var fetching = false

    func refreshPublicIP(for networkSample: NetworkSample? = nil, force: Bool = false) {
        guard settings.value.network.fetchPublicIP else { publicIP = nil; return }
        let net = networkSample ?? sample
        let key = (net.primary ?? "") + (net.primaryInterface?.ipv4.first ?? "")
        let stale = Date().timeIntervalSince(lastPublicFetch) > 900
        guard force || stale || key != lastPublicKey, !fetching, net.primary != nil else { return }
        fetching = true
        lastPublicKey = key
        lastPublicFetch = Date()
        Task { [weak self] in
            var ip: String?
            if let url = URL(string: "https://api.ipify.org"),
                let (data, _) = try? await URLSession.shared.data(from: url),
                let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !s.isEmpty, s.count < 64 {
                ip = s
            }
            self?.publicIP = ip
            self?.fetching = false
        }
    }
}

@MainActor
final class SensorsStore: ObservableObject {
    @Published var sample = SensorsSample()
    @Published var cpuHistory = History()
    @Published var gpuHistory = History()
}

@MainActor
final class BatteryStore: ObservableObject {
    @Published var sample = BatterySample()
}
