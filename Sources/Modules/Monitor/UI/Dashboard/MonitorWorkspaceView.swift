import SwiftUI
import XCastKit

struct MonitorWorkspaceView: View {
    @ObservedObject var services: MonitorServices
    @State private var selectedKind: ModuleKind = .cpu
    @State private var tick = 0
    @State private var timer: Timer?

    private var enabledKinds: [ModuleKind] {
        services.settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
    }

    var body: some View {
        let _ = tick
        let kinds = enabledKinds
        let activeKind = kinds.contains(selectedKind) ? selectedKind : (kinds.first ?? .cpu)
        VStack(spacing: 0) {
            healthBanner(kinds: kinds)
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
            HStack(spacing: 0) {
                rail(kinds: kinds, active: activeKind)
                    .frame(width: 236)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 1)
                MonitorDetail(kind: activeKind)
                    .monitorEnvironment(services)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            services.monitor.setLauncherViewing(true)
            timer = MainThread.repeating(every: 1, tolerance: 0.2) { tick &+= 1 }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
            services.monitor.setLauncherViewing(false)
            services.monitor.releaseDropdownData()
        }
    }

    private func healthBanner(kinds: [ModuleKind]) -> some View {
        let issues = Health.issues(kinds: kinds, services: services)
        return HStack(spacing: 8) {
            if let first = issues.first {
                Image(systemName: first.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(first.status.color)
                Text(first.text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if issues.count > 1 {
                    Text("+\(issues.count - 1) more")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                XCastStatusDot(color: Palette.good, size: 7)
                Text("All systems normal")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                services.openActivityMonitor()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 11))
                    Text("Activity Monitor")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .xcastCard(radius: 6)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func rail(kinds: [ModuleKind], active: ModuleKind) -> some View {
        let monitor = services.monitor
        return ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(kinds) { kind in
                    let entry = railEntry(for: kind, monitor: monitor)
                    let isSelected = kind == active
                    Button {
                        selectedKind = kind
                    } label: {
                        HStack(spacing: 9) {
                            XCastIconBadge(symbol: kind.symbol,
                                           color: MonitorModule.railColors[kind] ?? XCastAccent.monitor,
                                           size: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.title)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let sub = entry.subtitle, !sub.isEmpty {
                                    Text(sub)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 6)
                            Text(entry.value)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .xcastCard(selected: isSelected, radius: 8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
        }
    }

    private func railEntry(for kind: ModuleKind, monitor: Monitor) -> MonitorRailEntry {
        let config = services.settings.value
        switch kind {
        case .cpu: return MonitorRail.cpu(monitor.cpu.sample)
        case .gpu: return MonitorRail.gpu(monitor.gpu.sample)
        case .memory: return MonitorRail.memory(monitor.memory.sample)
        case .disk: return MonitorRail.disk(monitor.disk.sample, volumePath: config.disk.volumePath)
        case .network: return MonitorRail.network(monitor.network.sample, bits: config.network.useBits)
        case .sensors: return MonitorRail.sensors(monitor.sensors.sample, unit: config.tempUnit)
        case .battery: return MonitorRail.battery(monitor.battery.sample)
        case .time: return MonitorRail.time(Date())
        case .weather: return MonitorRail.weather(services.weather, unit: config.tempUnit)
        }
    }
}
