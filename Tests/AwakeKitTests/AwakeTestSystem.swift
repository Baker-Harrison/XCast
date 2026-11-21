import Foundation
import XCastKit
@testable import AwakeKit

@MainActor
final class FakeReadings: TriggerReadings {
    var now = Date()
    var power = PowerReading(onAC: true, batteryPercent: 80)
    var runningBundleIDs: Set<String> = []
    var externalDisplay = false
    var ssid: String?
    var audioPlaying = false
    var usbDevices: [String] = []
}

@MainActor
final class FakeAwakeSystem {
    final class Assertion {}

    var power = PowerReading(onAC: true, batteryPercent: 80)
    var idle: TimeInterval = 0
    var runningApps: Set<String> = []
    var closedDisplayDisabled = false
    var closedDisplayChangeSucceeds = true
    var cursorNudges = 0
    var drivePings: [[String]] = []
    var keepDisplayOnRequests: [Bool] = []
    let readings = FakeReadings()
    var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)

    var system: AwakeSystem {
        AwakeSystem(
            holdAwake: { [unowned self] _, keepDisplayOn in
                keepDisplayOnRequests.append(keepDisplayOn)
                return keepDisplayOn ? [Assertion(), Assertion()] : [Assertion()]
            },
            isClosedDisplaySleepDisabled: { [unowned self] in closedDisplayDisabled },
            setClosedDisplaySleepDisabled: { [unowned self] value in
                guard closedDisplayChangeSucceeds else { return false }
                closedDisplayDisabled = value
                return true
            },
            power: { [unowned self] in power },
            idleSeconds: { [unowned self] in idle },
            isAppRunning: { [unowned self] in runningApps.contains($0) },
            nudgeCursor: { [unowned self] in cursorNudges += 1 },
            pingDrives: { [unowned self] in drivePings.append($0) },
            fileSize: { _ in 0 },
            readings: { [unowned self] in readings })
    }

    func module(_ context: ModuleContext = .sandboxed("awake")) -> AwakeModule {
        AwakeModule(context: context, system: system, now: { [unowned self] in clock })
    }

    func advance(_ seconds: TimeInterval) { clock.addTimeInterval(seconds) }
}
