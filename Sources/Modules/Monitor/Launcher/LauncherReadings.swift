import AppKit
import Foundation

@MainActor
final class LauncherReadings {
    private(set) var sample: LauncherSample?
    private var lastRequest = Date.distantPast
    private var inFlight = false

    private(set) var publicIP: String?
    private var publicIPFetched = Date.distantPast
    private var publicIPKey = ""
    private var fetchingPublicIP = false

    private var fetchingProcesses = false
    private var processes: [ProcessRow] = []
    private var processesTaken = Date.distantPast

    func refreshIfStale() {
        let now = Date()
        guard !inFlight, now.timeIntervalSince(lastRequest) > 2 else { return }
        lastRequest = now
        inFlight = true
        Monitor.shared.launcherSample { [weak self] sample in
            guard let self else { return }
            self.sample = sample
            if sample.isComplete {
                self.inFlight = false
                self.refreshPublicIPIfNeeded(sample.network)
            }
        }
    }

    func refreshWeatherIfStale() {
        let now = Date()
        let weather = WeatherStore.shared
        if weather.hasLocation, weather.lastUpdated.map({ now.timeIntervalSince($0) > 600 }) ?? true {
            weather.refresh(force: true)
        }
    }

    func releaseMemory() {
        sample = nil
        processes = []
        processesTaken = .distantPast
    }

    var cpu: CPUSample? {
        sample?.cpu ?? (Monitor.shared.cpu.total.values.isEmpty ? nil : Monitor.shared.cpu.sample)
    }

    var memory: MemorySample? {
        sample?.memory ?? (Monitor.shared.memory.usage.values.isEmpty ? nil : Monitor.shared.memory.sample)
    }

    var gpu: GPUSample? {
        sample?.gpu ?? (Monitor.shared.gpu.history.values.isEmpty ? nil : Monitor.shared.gpu.sample)
    }

    var disk: DiskSample? {
        sample?.disk ?? (Monitor.shared.disk.sample.volumes.isEmpty ? nil : Monitor.shared.disk.sample)
    }

    var diskRatesPending: Bool { sample?.diskRatesPending ?? false }

    var network: NetworkSample? {
        sample?.network ?? (Monitor.shared.network.download.values.isEmpty ? nil : Monitor.shared.network.sample)
    }

    var networkRatesPending: Bool { sample?.networkRatesPending ?? false }

    var sensors: SensorsSample? {
        sample?.sensors ?? (Monitor.shared.sensors.cpuHistory.values.isEmpty ? nil : Monitor.shared.sensors.sample)
    }

    var battery: BatterySample? {
        sample?.battery ?? (Monitor.shared.battery.history.values.isEmpty ? nil : Monitor.shared.battery.sample)
    }

    var currentPublicIP: String? { publicIP ?? Monitor.shared.network.publicIP }

    private func refreshPublicIPIfNeeded(_ network: NetworkSample?) {
        guard AppSettings.shared.config.network.fetchPublicIP else { publicIP = nil; return }
        guard let network, network.primary != nil, !fetchingPublicIP else { return }
        let key = (network.primary ?? "") + (network.primaryInterface?.ipv4.first ?? "")
        guard key != publicIPKey || Date().timeIntervalSince(publicIPFetched) > 900 else { return }
        fetchingPublicIP = true
        publicIPKey = key
        publicIPFetched = Date()
        Task { [weak self] in
            var ip: String?
            if let url = URL(string: "https://api.ipify.org"),
            let (data, _) = try? await URLSession.shared.data(from: url),
            let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty, s.count < 64 {
                ip = s
            }
            self?.publicIP = ip
            self?.fetchingPublicIP = false
        }
    }

    func topProcesses() -> [ProcessRow] {
        if !fetchingProcesses, Date().timeIntervalSince(processesTaken) > 2 {
            fetchingProcesses = true
            Task { [weak self] in
                let rows = await Monitor.shared.topProcesses()
                guard let self else { return }
                self.processes = rows
                self.processesTaken = Date()
                self.fetchingProcesses = false
            }
        }
        return processes
    }
}
