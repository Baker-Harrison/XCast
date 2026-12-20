import Foundation
import Testing
import XCastKit
@testable import AwakeKit

@MainActor
struct AwakeSessionTests {
    let fake = FakeAwakeSystem()

    @Test func retryRestoresSleepAfterDenial() {
        let awake = fake.module()
        fake.closedDisplayDisabled = true
        fake.closedDisplayChangeSucceeds = false
        awake.sessions.recoverClosedDisplayIfNeeded()
        #expect(awake.sessions.restoreFailed)
        fake.closedDisplayChangeSucceeds = true
        awake.sessions.recoverClosedDisplayIfNeeded()
        #expect(!awake.sessions.restoreFailed)
        #expect(!fake.closedDisplayDisabled)
    }

    @Test func startingHoldsTheSystemAndDisplayAwake() {
        let awake = fake.module()
        awake.sessions.start(.indefinite)
        #expect(awake.sessions.isActive)
        #expect(awake.sessions.heldAssertionCount == 2)
        #expect(awake.settings.value.stats.sessions == 1)
    }

    @Test func allowingDisplaySleepHoldsOnlyTheSystem() {
        let awake = fake.module()
        var options = SessionOptions()
        options.allowDisplaySleep = true
        awake.sessions.start(.indefinite, options: options)
        #expect(awake.sessions.heldAssertionCount == 1)
    }

    @Test func endingReleasesEverythingAndRecordsTheElapsedTime() {
        let awake = fake.module()
        awake.sessions.start(.indefinite)
        fake.advance(90)
        awake.sessions.end(reason: "done")
        #expect(!awake.sessions.isHoldingAwake)
        #expect(awake.settings.value.stats.totalSeconds == 90)
        #expect(awake.settings.value.stats.longestSeconds == 90)
    }

    @Test func timedSessionsEndWhenTheirTimeIsUp() {
        let awake = fake.module()
        awake.sessions.start(.duration(60))
        fake.advance(59)
        awake.sessions.tick()
        #expect(awake.sessions.isActive)
        fake.advance(1)
        awake.sessions.tick()
        #expect(!awake.sessions.isActive)
        #expect(awake.context.detachedHost?.notifications.last?.body == "The session’s time is up.")
    }

    @Test func extendingAddsToTheDeadlineAndTheDuration() {
        let awake = fake.module()
        awake.sessions.start(.duration(600))
        fake.advance(300)
        awake.sessions.extend(by: 600)
        #expect(awake.sessions.session?.kind == .duration(1200))
        #expect(awake.sessions.session?.remaining(at: fake.clock) == 900)
    }

    @Test func indefiniteSessionsCannotBeExtended() {
        let awake = fake.module()
        awake.sessions.start(.indefinite)
        awake.sessions.extend(by: 600)
        #expect(awake.sessions.session?.endDate == nil)
    }

    @Test func appSessionsEndWhenTheAppQuits() {
        let awake = fake.module()
        fake.runningApps = ["com.example.render"]
        awake.sessions.start(.whileApp(bundleID: "com.example.render", name: "Render"))
        awake.sessions.tick()
        awake.sessions.tick()
        #expect(awake.sessions.isActive)
        fake.runningApps = []
        awake.sessions.tick()
        awake.sessions.tick()
        #expect(!awake.sessions.isActive)
    }

    @Test func batteryPowerEndsSessionsThatAskForIt() {
        let awake = fake.module()
        var options = SessionOptions()
        options.endOnBatteryPower = true
        awake.sessions.start(.indefinite, options: options)
        fake.power = PowerReading(onAC: false, batteryPercent: 90)
        for _ in 0..<5 { awake.sessions.tick() }
        #expect(!awake.sessions.isActive)
    }

    @Test func lowBatteryEndsSessionsAtTheirThreshold() {
        let awake = fake.module()
        var options = SessionOptions()
        options.batteryThresholdEnabled = true
        options.batteryThreshold = 20
        awake.sessions.start(.indefinite, options: options)
        fake.power = PowerReading(onAC: false, batteryPercent: 25)
        for _ in 0..<5 { awake.sessions.tick() }
        #expect(awake.sessions.isActive)
        fake.power = PowerReading(onAC: false, batteryPercent: 20)
        for _ in 0..<5 { awake.sessions.tick() }
        #expect(!awake.sessions.isActive)
    }

    @Test func idleCursorIsNudgedOnSchedule() {
        let awake = fake.module()
        var options = SessionOptions()
        options.moveCursor = true
        options.moveCursorMinutes = 1
        awake.sessions.start(.indefinite, options: options)
        fake.idle = 120
        fake.advance(30)
        awake.sessions.tick()
        #expect(fake.cursorNudges == 0)
        fake.advance(30)
        awake.sessions.tick()
        #expect(fake.cursorNudges == 1)
    }

    @Test func drivesArePingedWhileASessionRuns() {
        let awake = fake.module()
        awake.settings.update {
            $0.driveAliveEnabled = true
            $0.driveAliveVolumes = ["/Volumes/Backup"]
            $0.driveAliveIntervalSeconds = 60
        }
        awake.sessions.start(.indefinite)
        awake.sessions.tick()
        fake.advance(30)
        awake.sessions.tick()
        fake.advance(30)
        awake.sessions.tick()
        #expect(fake.drivePings == [["/Volumes/Backup"], ["/Volumes/Backup"]])
    }

    @Test func warnsOnceBeforeATimedSessionEnds() {
        let awake = fake.module()
        awake.settings.update { $0.notifyBeforeEndMinutes = 5 }
        awake.sessions.start(.duration(600))
        fake.advance(240)
        awake.sessions.tick()
        fake.advance(60)
        awake.sessions.tick()
        fake.advance(10)
        awake.sessions.tick()
        let warnings = awake.context.detachedHost?.notifications.filter { $0.title == "Session ending soon" }
        #expect(warnings?.count == 1)
    }

    @Test func closedDisplaySleepFollowsTheSessionAndFallsBackWhenRefused() {
        let awake = fake.module()
        var options = SessionOptions()
        options.preventClosedDisplaySleep = true
        awake.sessions.start(.indefinite, options: options)
        #expect(fake.closedDisplayDisabled)
        awake.sessions.end(reason: nil)
        #expect(!fake.closedDisplayDisabled)

        fake.closedDisplayChangeSucceeds = false
        awake.sessions.start(.indefinite, options: options)
        #expect(awake.sessions.session?.options.preventClosedDisplaySleep == false)
    }

    @Test func downloadSessionsEndWhenTheFileStopsGrowingOrDisappears() {
        let awake = fake.module()
        awake.sessions.start(.whileDownloading(path: "/tmp/big.zip"))
        let id = fake.clock
        awake.sessions.applyDownloadProbe(10, path: "/tmp/big.zip", sessionID: id)
        fake.advance(121)
        awake.sessions.applyDownloadProbe(10, path: "/tmp/big.zip", sessionID: id)
        #expect(!awake.sessions.isActive)

        awake.sessions.start(.whileDownloading(path: "/tmp/big.zip"))
        awake.sessions.applyDownloadProbe(nil, path: "/tmp/big.zip", sessionID: fake.clock)
        #expect(!awake.sessions.isActive)
    }

    @Test func startAndEndNotificationsFollowThePreferences() {
        let awake = fake.module()
        awake.settings.update { $0.notifyOnStart = true; $0.notifyOnEnd = false }
        awake.sessions.start(.indefinite)
        awake.sessions.end(reason: "x")
        #expect(awake.context.detachedHost?.notifications.map(\.title) == ["Session started"])
    }

    @Test func togglingAnOptionEditsTheRunningSessionOrTheDefaults() {
        let awake = fake.module()
        awake.toggle(.allowDisplaySleep)
        #expect(awake.settings.value.defaultOptions.allowDisplaySleep)
        awake.sessions.start(.indefinite)
        awake.toggle(.allowDisplaySleep)
        #expect(awake.sessions.session?.options.allowDisplaySleep == false)
        #expect(awake.settings.value.defaultOptions.allowDisplaySleep)
    }

    @Test func sleepEndsSessionsOnlyWhenAsked() {
        let awake = fake.module()
        awake.sessions.start(.indefinite)
        awake.systemWillSleep()
        #expect(awake.sessions.isActive)
        awake.settings.update { $0.endSessionOnSleep = true }
        awake.systemWillSleep()
        #expect(!awake.sessions.isActive)
    }

    @Test func menuBarShowsTheCountdownOnlyDuringASession() {
        let awake = fake.module()
        #expect(awake.menuBarStatus == nil)
        awake.sessions.start(.duration(3600))
        #expect(awake.menuBarStatus?.symbol == "bolt.fill")
        #expect(awake.menuBarStatus?.text != nil)
        awake.settings.update { $0.showRemainingTime = false }
        #expect(awake.menuBarStatus?.text == nil)
    }

    @Test func stoppingTheModuleEndsTheSessionQuietly() {
        let awake = fake.module()
        awake.start()
        awake.sessions.start(.indefinite)
        awake.stop()
        #expect(!awake.sessions.isActive)
        #expect(awake.context.detachedHost?.notifications.isEmpty == true)
        #expect(awake.context.detachedHost?.isMenuBarStatusVisible("awake") == false)
    }

    @Test func preferencesSurviveARelaunch() {
        let context = ModuleContext.sandboxed("awake-relaunch")
        fake.module(context).settings.update { $0.iconStyle = .cup }
        #expect(fake.module(context).settings.value.iconStyle == .cup)
    }
}
