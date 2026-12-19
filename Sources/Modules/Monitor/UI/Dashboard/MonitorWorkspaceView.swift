import SwiftUI
import XCastKit

struct MonitorWorkspaceView: View {
    @ObservedObject var services: MonitorServices
    @State private var hoveredKind: ModuleKind?
    @Environment(\.colorScheme) private var colorScheme

    private var enabledKinds: [ModuleKind] {
        services.settings.value.enabledModules.filter { $0 != .battery || BatteryReader.hasBattery }
    }

    var body: some View {
        let kinds = enabledKinds
        let activeKind = kinds.contains(services.selectedKind) ? services.selectedKind : (kinds.first ?? .cpu)
        VStack(spacing: 0) {
            MonitorHealthStrip(kinds: kinds)
            XCastHairline()
            HStack(spacing: 0) {
                rail(kinds: kinds, active: activeKind).frame(width: 254)
                XCastHairline(.vertical)
                MonitorDetail(kind: activeKind).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .monitorEnvironment(services)
        .onAppear {
            services.monitor.setLauncherViewing(true)
            if services.config.time.showEvents { services.calendar.reload() }
            if services.config.weather.enabled { services.monitor.refreshWeatherIfStale() }
        }
        .onDisappear {
            services.monitor.setLauncherViewing(false)
            services.monitor.releaseDropdownData()
        }
    }

    private func rail(kinds: [ModuleKind], active: ModuleKind) -> some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(kinds) { kind in
                    let isSelected = kind == active, isHovered = hoveredKind == kind
                    Button { withAnimation(.snappy(duration: 0.16, extraBounce: 0)) { services.selectedKind = kind } } label: {
                        HStack(spacing: 11) {
                            Image(systemName: kind.symbol).font(.system(size: 14.5, weight: .medium)).symbolRenderingMode(.hierarchical)
                                .foregroundStyle(isSelected ? Color.primary : XCastSurface.secondaryInk(for: colorScheme)).frame(width: 20)
                            Text(kind.title).font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.primary : XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1)
                            Spacer(minLength: 6)
                            MonitorRailValue(kind: kind, isSelected: isSelected)
                        }
                        .padding(.horizontal, 12).frame(height: 42)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(XCastSurface.elevated(for: colorScheme))
                                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.05), radius: 6, y: 2)
                            } else if isHovered {
                                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(XCastSurface.hoverFill(for: colorScheme))
                            }
                        }
                        .overlay {
                            if isSelected { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(XCastSurface.subtleBorder(for: colorScheme), lineWidth: 0.5) }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredKind = $0 ? kind : (hoveredKind == kind ? nil : hoveredKind) }
                }
            }
            .padding(10)
        }
    }
}

private struct MonitorHealthStrip: View {
    let kinds: [ModuleKind]
    @EnvironmentObject private var services: MonitorServices
    @EnvironmentObject private var cpu: CPUStore
    @EnvironmentObject private var memory: MemoryStore
    @EnvironmentObject private var disk: DiskStore
    @EnvironmentObject private var network: NetworkStore
    @EnvironmentObject private var sensors: SensorsStore
    @EnvironmentObject private var battery: BatteryStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let issues = Health.issues(kinds: kinds, services: services)
        HStack(spacing: 9) {
            if let first = issues.first {
                XCastStatusDot(color: first.status.color, size: 7)
                Text(first.text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                if issues.count > 1 { Text("+\(issues.count - 1) more").font(.system(size: 12)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme)) }
            } else {
                XCastStatusDot(color: Palette.good, size: 7)
                Text("All systems normal").font(.system(size: 12.5, weight: .medium)).foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
            }
            Spacer()
            Button { services.openSettings() } label: {
                Image(systemName: "gearshape").frame(width: 28, height: 28)
            }.buttonStyle(.plain).accessibilityLabel("Monitor settings")
            Button { services.openActivityMonitor() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 11.5, weight: .semibold))
                    Text("Activity Monitor").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.primary).padding(.horizontal, 11).padding(.vertical, 6)
                .background(Capsule().fill(XCastSurface.control(for: colorScheme)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18).frame(height: 46)
    }
}

private struct MonitorRailValue: View {
    let kind: ModuleKind, isSelected: Bool
    @EnvironmentObject private var services: MonitorServices
    @EnvironmentObject private var settings: MonitorConfig
    @EnvironmentObject private var cpu: CPUStore
    @EnvironmentObject private var gpu: GPUStore
    @EnvironmentObject private var memory: MemoryStore
    @EnvironmentObject private var disk: DiskStore
    @EnvironmentObject private var network: NetworkStore
    @EnvironmentObject private var sensors: SensorsStore
    @EnvironmentObject private var battery: BatteryStore
    @EnvironmentObject private var weather: WeatherStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let _ = (cpu.sample, gpu.sample, memory.sample, disk.sample, network.sample, sensors.sample, battery.sample, weather.current, settings.value)
        if kind == .time {
            TimelineView(.everyMinute) { valueText(MonitorRail.time($0.date).value) }
        } else {
            valueText(MonitorRail.entry(for: kind, services: services).value)
        }
    }

    private func valueText(_ text: String) -> some View {
        Text(text.replacingOccurrences(of: "  ↑", with: "\n↑"))
            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium)).monospacedDigit()
            .multilineTextAlignment(.trailing).minimumScaleFactor(0.82)
            .foregroundStyle(isSelected ? Color.primary : XCastSurface.secondaryInk(for: colorScheme)).lineLimit(2)
    }
}
