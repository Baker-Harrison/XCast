import SwiftUI

struct MonitorDetail: View {
    let kind: ModuleKind
    @EnvironmentObject var services: MonitorServices

    var body: some View {
        ScrollView {
            DashboardSection(kind: kind)
                .environment(\.metricRowLayout, .detail)
        }
        .onAppear { services.monitor.setLauncherFocus(kind) }
        .id(kind)
    }
}
