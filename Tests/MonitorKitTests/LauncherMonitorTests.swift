import AppKit
import SwiftUI
import XCTest
import XCastKit
@testable import MonitorKit

@MainActor
final class LauncherMonitorTests: XCTestCase {
    private let allKinds: Set<ModuleKind> = [.cpu, .gpu, .memory, .disk, .network, .sensors, .battery]

    func testStopCancelsPendingWeatherRefresh() async {
        let services = MonitorServices(context: .sandboxed("weather-stop"), moduleID: "monitor")
        services.config.weather.enabled = true
        services.config.weather.useCurrentLocation = false
        services.config.weather.location = nil
        services.weather.refresh(force: true)
        XCTAssertTrue(services.weather.loading)
        services.weather.stop()
        await Task.yield()
        XCTAssertFalse(services.weather.loading)
        XCTAssertNil(services.weather.error)
    }

    func testViewersAreOpenWhileEitherSurfaceIsShowing() {
        var viewers = MonitorViewers()
        XCTAssertFalse(viewers.isOpen)
        viewers.launcherOpen = true
        XCTAssertTrue(viewers.isOpen)
        viewers.dashboardOpen = true
        viewers.launcherOpen = false
        XCTAssertTrue(viewers.isOpen)
        viewers.dashboardOpen = false
        XCTAssertFalse(viewers.isOpen)
    }

    func testLauncherFocusIsTheOnlyExpandedKindWhileLauncherIsOpen() {
        var viewers = MonitorViewers(launcherOpen: true, launcherFocus: .memory)
        XCTAssertEqual(viewers.expanded(dashboard: [.cpu, .disk]), [.memory])
        viewers.dashboardOpen = true
        XCTAssertEqual(viewers.expanded(dashboard: [.cpu, .disk]), [.cpu, .disk, .memory])
        viewers.launcherOpen = false
        XCTAssertEqual(viewers.expanded(dashboard: [.cpu]), [.cpu])
    }

    func testFocusIsIgnoredWhenLauncherIsClosed() {
        let viewers = MonitorViewers(dashboardOpen: false, launcherOpen: false, launcherFocus: .cpu)
        XCTAssertTrue(viewers.expanded(dashboard: [.disk]).isEmpty)
    }

    func testLauncherFocusSamplesProcessesAndFullSensors() {
        func plan(_ viewers: MonitorViewers) -> SamplePlan {
            makeSamplePlan(SampleContext(labelVisible: false, dropdownOpen: viewers.isOpen, enabled: allKinds,
                                         expanded: viewers.expanded(dashboard: []), hasBattery: true))
        }
        let browsing = plan(MonitorViewers(launcherOpen: true))
        XCTAssertTrue(browsing.cpu && browsing.memory && browsing.network)
        XCTAssertFalse(browsing.processes)
        XCTAssertEqual(browsing.sensors, .summary)

        XCTAssertTrue(plan(MonitorViewers(launcherOpen: true, launcherFocus: .cpu)).processes)
        XCTAssertTrue(plan(MonitorViewers(launcherOpen: true, launcherFocus: .memory)).processes)
        XCTAssertEqual(plan(MonitorViewers(launcherOpen: true, launcherFocus: .sensors)).sensors, .full)
        XCTAssertEqual(plan(MonitorViewers(launcherOpen: true, launcherFocus: .battery)).battery, .full)
    }

    func testNothingIsSampledForTheLauncherOnceItCloses() {
        let closed = makeSamplePlan(SampleContext(labelVisible: false, dropdownOpen: MonitorViewers().isOpen, enabled: allKinds,
                                                  hasBattery: true))
        XCTAssertFalse(closed.needsSample)
    }

    func testLauncherSamplesAtLeastOncePerSecond() {
        XCTAssertEqual(SamplerTiming.interval(5, launcherViewing: true), 1)
        XCTAssertEqual(SamplerTiming.interval(5, launcherViewing: false), 5)
        XCTAssertEqual(SamplerTiming.interval(0.5, launcherViewing: true), 0.5)
    }

    func testRailSummarisesEachReading() {
        var cpu = CPUSample()
        cpu.user = 0.2
        cpu.system = 0.1
        XCTAssertEqual(MonitorRail.cpu(cpu).value, "30%")
        XCTAssertTrue(MonitorRail.cpu(cpu).subtitle?.contains("System 10%") ?? false)

        var memory = MemorySample()
        memory.total = 16 * 1024 * 1024 * 1024
        memory.app = 8 * 1024 * 1024 * 1024
        XCTAssertEqual(MonitorRail.memory(memory).value, "50%")
        XCTAssertTrue(MonitorRail.memory(memory).subtitle?.contains("Pressure Normal") ?? false)

        XCTAssertEqual(MonitorRail.disk(DiskSample(), volumePath: nil).value, "—")
    }

    func testHeadingIsCalmWithoutIssuesAndListsProblemsOtherwise() {
        XCTAssertEqual(MonitorRail.heading([]), "Everything looks normal")
        let issues = [Health.Issue(kind: .cpu, status: .warn, text: "CPU is busy"),
                      Health.Issue(kind: .memory, status: .bad, text: "Memory is critically low")]
        XCTAssertEqual(MonitorRail.heading(issues), "CPU is busy · Memory is critically low")
    }
}

@MainActor
final class LauncherMonitorRenderingTests: XCTestCase {
    func testEveryDetailPaneLaysOutInsideTheLauncherDetailArea() {
        let services = MonitorServices(context: .sandboxed("monitor-detail"), moduleID: "monitor")
        for kind in ModuleKind.allCases {
            let host = NSHostingView(rootView: MonitorDetail(kind: kind).environment(services).frame(width: 450, height: 420))
            host.frame = NSRect(x: 0, y: 0, width: 450, height: 420)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.fittingSize.width, 450, "\(kind)")
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
            XCTAssertNotNil(rep, "\(kind)")
        }
    }

    func testSystemMonitorCommandOpensTheLiveListAndEveryMetricCardDoToo() {
        let module = MonitorModule(context: .sandboxed("monitor-launcher"))
        let commands = module.commands()
        func isLiveList(_ command: ModuleCommand) -> Bool {
            if case .liveList = command.action { return true }
            return false
        }
        XCTAssertTrue(isLiveList(commands.first { $0.id == "dashboard" }!))
        let cards = commands.filter { if case .metric = $0.presentation.style { return true } else { return false } }
        XCTAssertFalse(cards.isEmpty)
        for card in cards where card.id != "weather" && card.id != "ip" {
            XCTAssertTrue(isLiveList(card), card.id)
        }
    }

    func testLiveListRowsCarryADetailViewForEveryEnabledSection() {
        let module = MonitorModule(context: .sandboxed("monitor-launcher"))
        let dashboard = module.commands().first { $0.id == "dashboard" }!
        guard case .liveList(_, _, _, let provider) = dashboard.action else { return XCTFail("expected a live list") }
        let rows = provider()
        XCTAssertEqual(rows.map(\.id), module.settings.value.enabledModules
            .filter { $0 != .battery || BatteryReader.hasBattery }.map(\.rawValue))
        XCTAssertTrue(rows.allSatisfy { row in
            guard case .view? = row.detail else { return false }
            return row.presentation.accessory != nil
        })
        XCTAssertEqual(Set(rows.compactMap(\.presentation.section)).count, 1)
    }
}
