import AppKit
import XCastKit

@MainActor
struct AwakeSystem {
    var holdAwake: (_ reason: String, _ keepDisplayOn: Bool) -> [AnyObject]
    var isClosedDisplaySleepDisabled: () -> Bool
    var setClosedDisplaySleepDisabled: (Bool) -> Bool
    var power: () -> PowerReading
    var idleSeconds: () -> TimeInterval
    var isAppRunning: (_ bundleID: String) -> Bool
    var nudgeCursor: () -> Void
    var pingDrives: ([String]) -> Void
    var fileSize: @Sendable (String) -> UInt64?
    var readings: () -> TriggerReadings
    var probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)? = nil

    static func live(preferences: PreferenceStore) -> AwakeSystem {
        let closedDisplay = ClosedDisplaySleep(preferences: preferences)
        return AwakeSystem(
            holdAwake: { reason, keepDisplayOn in
                [PowerAssertion(type: PowerAssertion.preventSystemSleep, reason: reason),
                 keepDisplayOn ? PowerAssertion(type: PowerAssertion.preventDisplaySleep, reason: reason) : nil]
                    .compactMap { $0 }
            },
            isClosedDisplaySleepDisabled: { closedDisplay.isDisabled },
            setClosedDisplaySleepDisabled: { closedDisplay.setDisabled($0) },
            power: SystemProbe.power,
            idleSeconds: SystemProbe.idleSeconds,
            isAppRunning: { id in NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == id } },
            nudgeCursor: SystemProbe.nudgeCursor,
            pingDrives: DriveAlive.ping,
            fileSize: SystemProbe.fileSize,
            readings: { ProbeContext() },
            probeAsync: { needed, bundleIDs in
                await Task.detached(priority: .utility) {
                    SystemProbe.probe(needed: needed, runningBundleIDs: bundleIDs)
                }.value
            })
    }
}
