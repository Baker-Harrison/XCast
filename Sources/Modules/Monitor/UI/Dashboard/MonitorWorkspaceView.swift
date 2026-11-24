import SwiftUI
import XCastKit

struct MonitorWorkspaceView: View {
    @ObservedObject var services: MonitorServices
    @State private var selectedKind: ModuleKind = .cpu
    @State private var tick = 0
    @State private var timer: Timer?
    @State private var hoveredKind: ModuleKind?
    @Environment(\.colorScheme) private var colorScheme

    private var enabledKinds: [ModuleKind] {
        services.settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
    }

    var body: some View {
        let _ = tick
        let kinds = enabledKinds
        let activeKind = kinds.contains(selectedKind) ? selectedKind : (kinds.first ?? .cpu)
        VStack(spacing: 0) {
            healthStrip(kinds: kinds)
            XCastHairline()
            HStack(spacing: 0) {
                rail(kinds: kinds, active: activeKind)
                    .frame(width: 218)
                XCastHairline(.vertical)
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

    private func healthStrip(kinds: [ModuleKind]) -> some View {
        let issues = Health.issues(kinds: kinds, services: services)
        return HStack(spacing: 9) {
            if let first = issues.first {
                XCastStatusDot(color: first.status.color, size: 6.5)
                Text(first.text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if issues.count > 1 {
                    Text("+\(issues.count - 1) more")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            } else {
                XCastStatusDot(color: Palette.good, size: 6.5)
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
                        .font(.system(size: 11, weight: .medium))
                    Text("Activity Monitor")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(XCastSurface.hoverFill(for: colorScheme))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }

    private func rail(kinds: [ModuleKind], active: ModuleKind) -> some View {
        let monitor = services.monitor
        return ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(kinds) { kind in
                    let entry = railEntry(for: kind, monitor: monitor)
                    let isSelected = kind == active
                    let isHovered = hoveredKind == kind
                    Button {
                        withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                            selectedKind = kind
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 13.5, weight: .medium))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.title)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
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
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                                .fill(isSelected ? XCastSurface.selectionFill(for: colorScheme) : (isHovered ? XCastSurface.hoverFill(for: colorScheme) : Color.clear))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredKind = hovering ? kind : (hoveredKind == kind ? nil : hoveredKind)
                    }
                }
            }
            .padding(10)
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
