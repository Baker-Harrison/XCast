import SwiftUI
import AppKit

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Dashboard: View {
    @EnvironmentObject var services: MonitorServices
    static let width: CGFloat = 340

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
            Divider()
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
                    Text("Nothing to show yet.").font(.system(size: 13))
                    Button("Choose What to Show…") { services.openSettings() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                StatusLine(kinds: kinds)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                VStack(spacing: 0) {
                    ForEach(kinds) { DashboardSection(kind: $0) }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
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
        VStack(alignment: .leading, spacing: 5) {
            if issues.isEmpty {
                Label("Everything looks normal", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.good)
            } else {
                ForEach(issues) { issue in
                    Label(issue.text, systemImage: issue.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(issue.status.color)
                        .onTapGesture { services.dashboard.expanded.insert(issue.kind) }
                }
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill((issues.first?.status.color ?? Palette.good).opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder((issues.first?.status.color ?? Palette.good).opacity(0.22), lineWidth: 0.5))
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
                state.expanded = anyOpen ? [] : kinds
            }
            Spacer()
            Button { services.openActivityMonitor() } label: { Image(systemName: "waveform.path.ecg") }
                .help("Open Activity Monitor")
            Button { services.openSettings() } label: { Image(systemName: "gearshape") }
                .help("System Monitor Settings…")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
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

func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false, capacity: Int = 90) -> some View {
    AreaGraph(series: series, maxValue: max, capacity: capacity, stacked: stacked, showGrid: false)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
}
