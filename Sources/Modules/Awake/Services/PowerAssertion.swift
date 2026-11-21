import AppKit
import IOKit.pwr_mgt
import XCastKit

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

struct ClosedDisplaySleep {
    private static let engagedKey = "awake.closedDisplayEngaged"
    let preferences: PreferenceStore

    var isDisabled: Bool { preferences.bool(forKey: Self.engagedKey) }

    @discardableResult
    func setDisabled(_ disableSleep: Bool) -> Bool {
        let purpose = disableSleep ? "keep your Mac awake while its display is closed" : "restore normal lid-close sleep"
        let source = "do shell script \"/usr/bin/pmset -a disablesleep \(disableSleep ? 1 : 0)\" with administrator privileges with prompt \"XCast needs permission to \(purpose).\""
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard error == nil else { return false }
        preferences.set(disableSleep, forKey: Self.engagedKey)
        return true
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

enum DriveAlive {
    static func ping(volumes: [String]) {
        DispatchQueue.global(qos: .utility).async {
            for v in volumes where FileManager.default.fileExists(atPath: v) {
                let url = URL(fileURLWithPath: v).appendingPathComponent(".xamphetamine-drivealive")
                try? Date().description.data(using: .utf8)?.write(to: url, options: .atomic)
            }
        }
    }
}
