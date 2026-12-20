import Foundation

@MainActor
enum Health {
    struct Issue: Identifiable, Equatable { let kind: ModuleKind, status: RowStatus, text: String; var id: ModuleKind { kind } }

    static func cpu(_ history: History) -> RowStatus { let a = history.average(last: 5); return a >= 0.9 ? .bad : (a >= 0.75 ? .warn : .ok) }
    static func memory(_ s: MemorySample) -> RowStatus { s.pressureLevel == 4 ? .bad : (s.pressureLevel == 2 ? .warn : .ok) }
    static func temperature(_ c: Double?) -> RowStatus { c.map { $0 >= 95 ? .bad : ($0 >= 85 ? .warn : .ok) } ?? .ok }
    static func temperatureWord(_ c: Double?) -> String { c.map { $0 >= 95 ? "Very hot" : ($0 >= 85 ? "Hot" : ($0 >= 70 ? "Warm" : "Normal")) } ?? "" }
    static func battery(_ b: BatterySample) -> RowStatus { (b.present && !b.isPluggedIn) ? (b.percent < 0.10 ? .bad : (b.percent < 0.20 ? .warn : .ok)) : .ok }
    static func disk(_ v: VolumeInfo?) -> RowStatus {
        guard let v, v.total > 0 else { return .ok }
        let free = Double(v.available) / Double(v.total)
        return (free < 0.05 || v.available < 10_000_000_000) ? .bad : ((free < 0.10 || v.available < 25_000_000_000) ? .warn : .ok)
    }

    static func issues(kinds: [ModuleKind], services: MonitorServices) -> [Issue] {
        let s = services.monitor.shadow, cfg = services.config
        return kinds.compactMap { k in
            switch k {
            case .cpu: let st = cpu(s.cpuTotal); return st == .ok ? nil : Issue(kind: k, status: st, text: st == .bad ? "CPU is maxed out" : "CPU is busy")
            case .memory: let st = memory(s.memory); return st == .ok ? nil : Issue(kind: k, status: st, text: st == .bad ? "Memory is critically low" : "Memory is running low")
            case .disk:
                let v = s.disk.volume(for: cfg.disk.volumePath), st = disk(v)
                return st == .ok ? nil : v.map { Issue(kind: k, status: st, text: "\($0.name) is \(st == .bad ? "almost" : "getting") full — \(Fmt.bytes($0.available)) left") }
            case .sensors: let st = temperature(s.sensors.cpu); return st == .ok ? nil : Issue(kind: k, status: st, text: st == .bad ? "Mac is very hot" : "Mac is running hot")
            case .battery: let st = battery(s.battery); return st == .ok ? nil : Issue(kind: k, status: st, text: "Battery low — \(Fmt.percent(s.battery.percent)) left")
            case .network: return s.netDown.values.count > 1 && s.network.primary == nil ? Issue(kind: k, status: .warn, text: "No network connection") : nil
            default: return nil
            }
        }
    }
}
