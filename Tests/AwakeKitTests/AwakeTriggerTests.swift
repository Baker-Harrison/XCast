import Foundation
import Testing
import XCastKit
@testable import AwakeKit

@MainActor
struct AwakeTriggerTests {
    let fake = FakeAwakeSystem()

    private func onPower(_ name: String = "Plugged in") -> Trigger {
        Trigger(name: name, conditions: [TriggerCondition(type: .powerAdapter)])
    }

    @Test func repeatedPowerProbesReleaseTheirSnapshotsSafely() {
        for _ in 0..<3 {
            autoreleasepool { _ = SystemProbe.power() }
        }
    }

    @Test func conditionsReadTheirReadings() {
        let readings = FakeReadings()
        readings.runningBundleIDs = ["com.apple.Safari"]
        readings.ssid = "Office"
        readings.usbDevices = ["Studio Display Camera"]
        readings.power = PowerReading(onAC: false, batteryPercent: 40)
        #expect(TriggerCondition(type: .appRunning, text: "com.apple.Safari").isSatisfied(by: readings))
        #expect(!TriggerCondition(type: .appRunning, text: "").isSatisfied(by: readings))
        #expect(TriggerCondition(type: .wifi, text: "Office").isSatisfied(by: readings))
        #expect(TriggerCondition(type: .usbDevice, text: "camera").isSatisfied(by: readings))
        #expect(!TriggerCondition(type: .batteryAbove, number: 50).isSatisfied(by: readings))
        #expect(TriggerCondition(type: .powerAdapter, negate: true).isSatisfied(by: readings))
    }

    @Test func schedulesWrapPastMidnightIntoThePreviousDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let night = TriggerCondition(type: .schedule, startMinutes: 22 * 60, endMinutes: 6 * 60, weekdays: [6])
        let fridayLate = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 23)))
        let saturdayEarly = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 2)))
        let saturdayLate = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 23)))
        #expect(night.isWithinSchedule(fridayLate, calendar: calendar))
        #expect(night.isWithinSchedule(saturdayEarly, calendar: calendar))
        #expect(!night.isWithinSchedule(saturdayLate, calendar: calendar))
    }

    @Test func aMatchingTriggerStartsItsSession() {
        let trigger = onPower()
        let plan = TriggerPlan.make(triggersEnabled: true, triggers: [trigger], current: nil, suppressed: [], matches: { _ in true })
        #expect(plan.start == trigger)
        #expect(plan.endReason == nil)
    }

    @Test func manualSessionsAreNeverReplacedByTriggers() {
        let manual = Session(kind: .indefinite, options: SessionOptions(), started: Date())
        let plan = TriggerPlan.make(triggersEnabled: true, triggers: [onPower()], current: manual, suppressed: [], matches: { _ in true })
        #expect(plan.start == nil)
        #expect(plan.endReason == nil)
    }

    @Test func triggerSessionsEndWhenTheirConditionsLapse() {
        let trigger = onPower("Desk")
        let running = Session(kind: .trigger(id: trigger.id, name: "Desk"), options: SessionOptions(), started: Date())
        let plan = TriggerPlan.make(triggersEnabled: true, triggers: [trigger], current: running, suppressed: [], matches: { _ in false })
        #expect(plan.endReason == TriggerPlan.noLongerMetReason("Desk"))
    }

    @Test func turningTriggersOffEndsTheirSession() {
        let trigger = onPower()
        let running = Session(kind: .trigger(id: trigger.id, name: trigger.name), options: SessionOptions(), started: Date())
        let plan = TriggerPlan.make(triggersEnabled: false, triggers: [trigger], current: running, suppressed: [trigger.id], matches: { _ in true })
        #expect(plan.endReason == TriggerPlan.triggersOffReason)
        #expect(plan.suppressed.isEmpty)
    }

    @Test func editedOptionsReachTheRunningTriggerSession() {
        var trigger = onPower()
        trigger.options.allowDisplaySleep = true
        let running = Session(kind: .trigger(id: trigger.id, name: trigger.name), options: SessionOptions(), started: Date())
        let plan = TriggerPlan.make(triggersEnabled: true, triggers: [trigger], current: running, suppressed: [], matches: { _ in true })
        #expect(plan.updatedOptions == trigger.options)
    }

    @Test func endingATriggerSessionByHandSuppressesItUntilItsConditionsReset() {
        let awake = fake.module()
        awake.settings.update { $0.triggersEnabled = true; $0.triggers = [onPower()] }
        awake.triggers.evaluate()
        #expect(awake.sessions.session?.isTrigger == true)

        awake.endSessionByUser()
        awake.triggers.evaluate()
        #expect(!awake.sessions.isActive)

        fake.readings.power = PowerReading(onAC: false, batteryPercent: 80)
        awake.triggers.evaluate()
        fake.readings.power = PowerReading(onAC: true, batteryPercent: 80)
        awake.triggers.evaluate()
        #expect(awake.sessions.session?.isTrigger == true)
    }

    @Test func theEngineReactsToTriggerEditsWithoutBeingAsked() {
        let awake = fake.module()
        awake.triggers.followSettings()
        awake.settings.update { $0.triggersEnabled = true; $0.triggers = [onPower()] }
        #expect(awake.triggers.isMonitoring)
        #expect(awake.sessions.session?.isTrigger == true)
        awake.settings.update { $0.triggersEnabled = false }
        #expect(!awake.triggers.isMonitoring)
        #expect(!awake.sessions.isActive)
        awake.triggers.stopFollowingSettings()
    }
}
