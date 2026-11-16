import XCastKit
import AppKit
import IOKit.pwr_mgt

final class PowerAssertion {
    private var id: IOPMAssertionID = 0

    init?(type: String, reason: String) {
        let result = IOPMAssertionCreateWithName(type as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 reason as CFString, &id)
        guard result == kIOReturnSuccess else { return nil }
    }

    deinit { IOPMAssertionRelease(id) }

    static let preventDisplaySleep = "PreventUserIdleDisplaySleep"
    static let preventSystemSleep = "PreventUserIdleSystemSleep"

    static func declareUserActivity() {
        var activityID: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("XCast Keep Awake activity" as CFString, kIOPMUserActiveLocal, &activityID)
        IOPMAssertionRelease(activityID)
    }
}

enum ClosedDisplay {
    private static let engagedKey = "awake.closedDisplayEngaged"

    static var isEngaged: Bool {
        get { PreferenceStore.standard.bool(forKey: engagedKey) }
        set { PreferenceStore.standard.set(newValue, forKey: engagedKey) }
    }

    @discardableResult
    static func set(_ disableSleep: Bool) -> Bool {
        let source = "do shell script \"/usr/bin/pmset -a disablesleep \(disableSleep ? 1 : 0)\" with administrator privileges with prompt \"XCast needs permission to \(disableSleep ? "keep your Mac awake while its display is closed" : "restore normal lid-close sleep").\""
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error == nil { isEngaged = disableSleep; return true }
        return false
    }
}

enum DisplayControl {
    static func sleepDisplayNow() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}
