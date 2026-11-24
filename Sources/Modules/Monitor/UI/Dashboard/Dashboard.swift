import SwiftUI
import AppKit
import XCastKit

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Dashboard: View {
    @EnvironmentObject var services: MonitorServices
    static let width: CGFloat = 356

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
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if kinds.isEmpty {
                VStack(spacing: 8) {
                    Text("Nothing to show yet.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Button("Choose What to Show…") { services.openSettings() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                StatusLine(kinds: kinds)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                XCastHairline()
                VStack(spacing: 0) {
                    ForEach(kinds) { DashboardSection(kind: $0) }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
        }
    }
}

private struct StatusLine: View {
    @EnvironmentObject var services: MonitorServices
    let kinds: [ModuleKind]
    @EnvironmentObject var cpu: CPUStore
    @EnvironmentObject var memory: MemoryStore
    @EnvironmentObject var disk: DiskStore
    @EnvironmentObject var sensors: SensorsStore
    @EnvironmentObject var battery: BatteryStore
    @EnvironmentObject var network: NetworkStore

    var body: some View {
        let issues = Health.issues(kinds: kinds, services: services)
        VStack(alignment: .leading, spacing: 6) {
            if issues.isEmpty {
                HStack(spacing: 8) {
                    XCastStatusDot(color: Palette.good, size: 6.5)
                    Text("All systems normal")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                }
            } else {
                ForEach(issues) { issue in
                    HStack(spacing: 8) {
                        XCastStatusDot(color: issue.status.color, size: 6.5)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DashboardFooter: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var state: DashboardState
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let kinds = Set(settings.value.enabledModules)
        let anyOpen = !state.expanded.isDisjoint(with: kinds)
        HStack(spacing: 14) {
            Button(anyOpen ? "Hide Details" : "Show All Details") {
                withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                    state.expanded = anyOpen ? [] : kinds
                }
            }
            Spacer()
            Button { services.openActivityMonitor() } label: {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .help("Open Activity Monitor")
            Button { services.openSettings() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .help("System Monitor Settings…")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
        AreaGraph(series: series, maxValue: maxValue, capacity: capacity, stacked: stacked, showGrid: layout == .detail)
            .frame(height: layout == .detail ? 68 : 42)
            .background(
                RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                    .fill(XCastSurface.wellFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous)
                    .strokeBorder(XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.pillRadius, style: .continuous))
    }
}

func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false, capacity: Int = 90) -> some View {
    MonitorGraphFrame(series: series, maxValue: max, stacked: stacked, capacity: capacity)
}
