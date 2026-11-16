import SwiftUI

struct MonitorDetail: View {
    let kind: ModuleKind

    var body: some View {
        ScrollView {
            DashboardSection(kind: kind)
                .environment(\.metricRowLayout, .detail)
        }
        .onAppear { Monitor.shared.setLauncherFocus(kind) }
        .id(kind)
    }
}
