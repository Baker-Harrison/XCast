import SwiftUI
import AppKit

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Dashboard: View {
    static let width: CGFloat = 340

    @ObservedObject var settings = AppSettings.shared
    @State private var contentHeight: CGFloat = 400

    var body: some View {
        let kinds = settings.config.enabledModules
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
            if settings.config.time.showEvents { CalendarStore.shared.reload() }
            if settings.config.weather.enabled {
                let w = WeatherStore.shared
                if w.lastUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true { w.refresh(force: true) }
            }
        }
    }
}

struct DashboardSections: View {
    let kinds: [ModuleKind]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if kinds.isEmpty {
                VStack(spacing: 8) {
                    Text("Nothing to show yet.").font(.system(size: 13))
                    Button("Choose What to Show…") { AppActions.openSettings() }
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
    let kinds: [ModuleKind]
    @ObservedObject var cpu = Monitor.shared.cpu
    @ObservedObject var memory = Monitor.shared.memory
    @ObservedObject var disk = Monitor.shared.disk
    @ObservedObject var sensors = Monitor.shared.sensors
    @ObservedObject var battery = Monitor.shared.battery
    @ObservedObject var network = Monitor.shared.network

    var body: some View {
        let issues = Health.issues(kinds: kinds)
        VStack(alignment: .leading, spacing: 5) {
            if issues.isEmpty {
                Label("Everything looks normal", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.good)
            } else {
                ForEach(issues) { issue in
                    Label(issue.text, systemImage: issue.status == .bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(issue.status.color)
                        .onTapGesture { DashboardState.shared.expanded.insert(issue.kind) }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill((issues.first?.status.color ?? Palette.good).opacity(0.12)))
    }
}

private struct DashboardFooter: View {
    @ObservedObject var state = DashboardState.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        let kinds = Set(settings.config.enabledModules)
        let anyOpen = !state.expanded.isDisjoint(with: kinds)
        HStack(spacing: 14) {
            Button(anyOpen ? "Hide Details" : "Show All Details") {
                state.expanded = anyOpen ? [] : kinds
            }
            Spacer()
            Button { AppActions.openActivityMonitor() } label: { Image(systemName: "waveform.path.ecg") }
                .help("Open Activity Monitor")
            Button { AppActions.openSettings() } label: { Image(systemName: "gearshape") }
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
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))
}
