import SwiftUI
import AppKit
import XCastKit

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Dashboard: View {
    @EnvironmentObject var services: MonitorServices
    static let width: CGFloat = 372

    @EnvironmentObject var settings: MonitorConfig
    @State private var contentHeight: CGFloat = 400

    var body: some View {
        let kinds = settings.value.enabledModules
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 90
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                DashboardSections(kinds: kinds)
                    .background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
            }
            .scrollIndicators(contentHeight > maxHeight ? .automatic : .never)
            .frame(height: min(max(contentHeight, 60), maxHeight))
            .onPreferenceChange(HeightKey.self) { h in
                if abs(h - contentHeight) > 0.5 { contentHeight = h }
            }
            XCastHairline()
            DashboardFooter()
        }
        .frame(width: Self.width)
        .onAppear {
            if settings.value.time.showEvents { services.calendar.reload() }
            if settings.value.weather.enabled {
                let w = services.weather
                if w.lastUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true { w.refresh(force: true) }
            }
        }
    }
}

struct DashboardSections: View {
    @EnvironmentObject var services: MonitorServices
    let kinds: [ModuleKind]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if kinds.isEmpty {
                VStack(spacing: 10) {
                    Text("Nothing to show yet.")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                    Button("Choose What to Show…") { services.openSettings() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                DashboardHeader(kinds: kinds)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                XCastHairline()
                VStack(spacing: 2) {
                    ForEach(kinds) { DashboardSection(kind: $0) }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
            }
        }
    }
}

private struct DashboardHeader: View {
    @EnvironmentObject var services: MonitorServices
    let kinds: [ModuleKind]
    @EnvironmentObject var cpu: CPUStore
    @EnvironmentObject var memory: MemoryStore
    @EnvironmentObject var disk: DiskStore
    @EnvironmentObject var sensors: SensorsStore
    @EnvironmentObject var battery: BatteryStore
    @EnvironmentObject var network: NetworkStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let issues = Health.issues(kinds: kinds, services: services)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("System")
                    .font(.system(size: 18, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(.primary)
                if issues.isEmpty {
                    StatusPill(text: "Normal", status: .ok)
                }
                Spacer()
                headerIconButton(symbol: "waveform.path.ecg", help: "Open Activity Monitor") {
                    services.openActivityMonitor()
                }
                headerIconButton(symbol: "gearshape", help: "System Monitor Settings…") {
                    services.openSettings()
                }
            }

            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(issues) { issue in
                        HStack(spacing: 8) {
                            XCastStatusDot(color: issue.status.color, size: 7)
                            Text(issue.text)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                                _ = services.dashboard.expanded.insert(issue.kind)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headerIconButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(XCastSurface.control(for: colorScheme)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct DashboardFooter: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var state: DashboardState
    @EnvironmentObject var settings: MonitorConfig
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let kinds = Set(settings.value.enabledModules)
        let anyOpen = !state.expanded.isDisjoint(with: kinds)
        HStack {
            Button {
                withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                    state.expanded = anyOpen ? [] : kinds
                }
            } label: {
                Text(anyOpen ? "Hide Details" : "Show All Details")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

struct DashboardSection: View {
    let kind: ModuleKind
    var body: some View {
        switch kind {
        case .cpu: CPUSection()
        case .gpu: GPUSection()
        case .memory: MemorySection()
        case .disk: DiskSection()
        case .network: NetworkSection()
        case .sensors: SensorsSection()
        case .battery: BatterySection()
        case .time: TimeSection()
        case .weather: WeatherSection()
        }
    }
}

private struct MonitorGraphFrame: View {
    let series: [GraphSeries]
    let maxValue: Double?
    let stacked: Bool
    let capacity: Int
    @Environment(\.metricRowLayout) private var layout
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let chart = AreaGraph(
            series: series,
            maxValue: maxValue,
            capacity: capacity,
            stacked: stacked,
            showGrid: layout == .detail,
            showLiveDot: true
        )
        if layout == .detail {
            chart
                .frame(height: 116)
                .padding(.vertical, 6)
                .xcastElevated(cornerRadius: 14)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            chart
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(XCastSurface.control(for: colorScheme).opacity(0.45))
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false, capacity: Int = 90) -> some View {
    MonitorGraphFrame(series: series, maxValue: max, stacked: stacked, capacity: capacity)
}
