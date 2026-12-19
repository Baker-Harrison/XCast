import SwiftUI
import XCastKit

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

    var body: some View {
        AreaGraph(series: series, maxValue: maxValue, capacity: capacity, stacked: stacked, showGrid: true, showLiveDot: true)
            .frame(height: 98)
            .overlay {
                if !series.contains(where: { $0.values.count > 1 }) {
                    Text("Collecting samples…").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .xcastElevated(cornerRadius: 14)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

func graph(_ series: [GraphSeries], max: Double? = 1, stacked: Bool = false, capacity: Int = 90) -> some View {
    MonitorGraphFrame(series: series, maxValue: max, stacked: stacked, capacity: capacity)
}
