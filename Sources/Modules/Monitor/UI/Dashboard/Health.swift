import Foundation

/// Plain-language judgement of the current readings. Shared by the status line at the top
/// of the dropdown and the colour of each row, so both always agree.
@MainActor
enum Health {
    struct Issue: Identifiable, Equatable {
        let kind: ModuleKind
        let status: RowStatus
        let text: String
        var id: ModuleKind { kind }
    }

    static func cpu(_ store: CPUStore) -> RowStatus {
        let recent = store.total.average(last: 5)
        if recent >= 0.9 { return .bad }
        if recent >= 0.75 { return .warn }
        return .ok
    }

    static func memory(_ s: MemorySample) -> RowStatus {
        switch s.pressureLevel {
        case 4: return .bad
        case 2: return .warn
        default: return .ok
        }
    }

    static func disk(_ v: VolumeInfo?) -> RowStatus {
        guard let v, v.total > 0 else { return .ok }
        let freeFraction = Double(v.available) / Double(v.total)
        if freeFraction < 0.05 || v.available < 10_000_000_000 { return .bad }
        if freeFraction < 0.10 || v.available < 25_000_000_000 { return .warn }
        return .ok
    }

    /// Celsius.
    static func temperature(_ c: Double?) -> RowStatus {
        guard let c else { return .ok }
        if c >= 95 { return .bad }
        if c >= 85 { return .warn }
        return .ok
    }

    static func temperatureWord(_ c: Double?) -> String {
        guard let c else { return "" }
        if c >= 95 { return "Very hot" }
        if c >= 85 { return "Hot" }
        if c >= 70 { return "Warm" }
        return "Normal"
    }

    static func battery(_ b: BatterySample) -> RowStatus {
        guard b.present, !b.isPluggedIn else { return .ok }
        if b.percent < 0.10 { return .bad }
        if b.percent < 0.20 { return .warn }
        return .ok
    }

    static func issues(kinds: [ModuleKind]) -> [Issue] {
        let m = Monitor.shared
        let cfg = AppSettings.shared.config
        var out: [Issue] = []
        for k in kinds {
            switch k {
            case .cpu:
                let s = cpu(m.cpu)
                if s != .ok { out.append(Issue(kind: k, status: s, text: s == .bad ? "CPU is maxed out" : "CPU is busy")) }
            case .memory:
                let s = memory(m.memory.sample)
                if s != .ok { out.append(Issue(kind: k, status: s, text: s == .bad ? "Memory is critically low" : "Memory is running low")) }
            case .disk:
                let v = m.disk.sample.volume(for: cfg.disk.volumePath)
                let s = disk(v)
                if s != .ok, let v {
                    out.append(Issue(kind: k, status: s, text: "\(v.name) is \(s == .bad ? "almost" : "getting") full — \(Fmt.bytes(v.available)) left"))
                }
            case .sensors:
                let s = temperature(m.sensors.sample.cpu)
                if s != .ok { out.append(Issue(kind: k, status: s, text: s == .bad ? "Mac is very hot" : "Mac is running hot")) }
            case .battery:
                let b = m.battery.sample
                let s = battery(b)
                if s != .ok { out.append(Issue(kind: k, status: s, text: "Battery low — \(Fmt.percent(b.percent)) left")) }
            case .network:
                // Only after at least one real sample, so we don't flash a warning on open.
                if m.network.download.values.count > 1 && m.network.sample.primary == nil {
                    out.append(Issue(kind: k, status: .warn, text: "No network connection"))
                }
            default:
                break
            }
        }
        return out
    }
}
