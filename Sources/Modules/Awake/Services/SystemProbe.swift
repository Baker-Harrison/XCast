import AppKit
import CoreAudio
import CoreWLAN
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import XCastKit

final class PowerAssertion {
    private var id: IOPMAssertionID = 0
    static let preventDisplaySleep = "PreventUserIdleDisplaySleep", preventSystemSleep = "PreventUserIdleSystemSleep"
    init?(type: String, reason: String) {
        guard IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id) == kIOReturnSuccess else { return nil }
    }
    deinit { IOPMAssertionRelease(id) }
    static func declareUserActivity() {
        var activityID: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("XCast Keep Awake activity" as CFString, kIOPMUserActiveLocal, &activityID)
        IOPMAssertionRelease(activityID)
    }
}

@MainActor
struct AwakeSystem {
    var holdAwake: (_ reason: String, _ keepDisplayOn: Bool) -> [AnyObject]
    var isClosedDisplaySleepDisabled: () -> Bool, setClosedDisplaySleepDisabled: (Bool) -> Bool
    var power: () -> PowerReading, idleSeconds: () -> TimeInterval, isAppRunning: (_ bundleID: String) -> Bool
    var nudgeCursor: () -> Void, pingDrives: ([String]) -> Void, fileSize: @Sendable (String) -> UInt64?
    var readings: () -> TriggerReadings
    var probeAsync: (@Sendable (Set<ConditionType>, Set<String>) async -> TriggerReadingsSnapshot)? = nil

    static func live(preferences: PreferenceStore) -> AwakeSystem {
        let key = "awake.closedDisplayEngaged"
        func disabled() -> Bool? {
            guard let result = try? Subprocess.capture("/usr/bin/pmset", arguments: ["-g"], timeout: 2),
                  result.status == 0 else { return nil }
            for line in String(decoding: result.data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                let fields = line.split(whereSeparator: \.isWhitespace)
                if fields.first == "SleepDisabled", fields.count == 2 { return Int(fields[1]).map { $0 != 0 } }
            }
            return nil
        }
        return AwakeSystem(
            holdAwake: { r, d in [PowerAssertion(type: PowerAssertion.preventSystemSleep, reason: r), d ? PowerAssertion(type: PowerAssertion.preventDisplaySleep, reason: r) : nil].compactMap { $0 } },
            isClosedDisplaySleepDisabled: { preferences.bool(forKey: key) },
            setClosedDisplaySleepDisabled: { disable in
                guard let current = disabled() else { return false }
                if current == disable {
                    if !disable { preferences.set(false, forKey: key) }
                    return true
                }
                let p = disable ? "keep your Mac awake while its display is closed" : "restore normal lid-close sleep"
                var err: NSDictionary?
                guard let script = NSAppleScript(source: "do shell script \"/usr/bin/pmset -a disablesleep \(disable ? 1 : 0)\" with administrator privileges with prompt \"XCast needs permission to \(p).\"") else { return false }
                script.executeAndReturnError(&err)
                guard err == nil else { return false }
                if disable { preferences.set(true, forKey: key) }
                guard disabled() == disable else { return false }
                preferences.set(disable, forKey: key)
                return true
            },
            power: SystemProbe.power, idleSeconds: SystemProbe.idleSeconds,
            isAppRunning: { id in NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == id } },
            nudgeCursor: SystemProbe.nudgeCursor, pingDrives: SystemProbe.pingDrives, fileSize: SystemProbe.fileSize,
            readings: { SystemProbe.probe(needed: Set(ConditionType.allCases), runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))) },
            probeAsync: { n, ids in await Task.detached(priority: .utility) { SystemProbe.probe(needed: n, runningBundleIDs: ids) }.value })
    }
}

struct TriggerReadingsSnapshot: TriggerReadings, Sendable {
    var now = Date(), power = PowerReading(onAC: true, batteryPercent: nil), runningBundleIDs: Set<String> = []
    var externalDisplay = false, ssid: String? = nil, audioPlaying = false, usbDevices: [String] = []
}

enum SystemProbe {
    static func sleepDisplayNow() { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["displaysleepnow"]; try? p.run() }

    static func probe(needed: Set<ConditionType>, runningBundleIDs: Set<String>) -> TriggerReadingsSnapshot {
        TriggerReadingsSnapshot(
            now: Date(), power: needed.contains(.powerAdapter) || needed.contains(.batteryAbove) ? power() : PowerReading(onAC: true, batteryPercent: nil),
            runningBundleIDs: runningBundleIDs, externalDisplay: needed.contains(.externalDisplay) ? hasExternalDisplay() : false,
            ssid: needed.contains(.wifi) ? currentSSID() : nil, audioPlaying: needed.contains(.audioPlaying) ? isAudioPlaying() : false,
            usbDevices: needed.contains(.usbDevice) ? usbDeviceNames() : [])
    }

    static func power() -> PowerReading {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return PowerReading(onAC: true, batteryPercent: nil) }
        let providing = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        var percent: Int?
        for ps in (IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as NSArray?) as [AnyObject]? ?? [] {
            guard let d = IOPSGetPowerSourceDescription(blob, ps as CFTypeRef)?.takeUnretainedValue() as? [String: Any],
                  d["Type"] as? String == "InternalBattery", let cur = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0 else { continue }
            percent = cur * 100 / max
        }
        return PowerReading(onAC: providing != "Battery Power", batteryPercent: percent)
    }

    static func hasExternalDisplay() -> Bool {
        var count: UInt32 = 0; CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    static func currentSSID() -> String? { CWWiFiClient.shared().interface()?.ssid() }

    static func isAudioPlaying() -> Bool {
        var dev = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size), running: UInt32 = 0
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return false }
        size = UInt32(MemoryLayout<UInt32>.size); addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &running) == noErr && running != 0
    }

    static func usbDeviceNames() -> [String] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var names = Set<String>()
        while case let s = IOIteratorNext(it), s != 0 {
            if let n = IORegistryEntryCreateCFProperty(s, "USB Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String { names.insert(n) }
            IOObjectRelease(s)
        }
        return names.sorted()
    }

    static func idleSeconds() -> TimeInterval { CGEventType(rawValue: ~0).map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0 }

    static func nudgeCursor() {
        PowerAssertion.declareUserActivity()
        guard let loc = CGEvent(source: nil)?.location else { return }
        CGWarpMouseCursorPosition(CGPoint(x: loc.x + 1, y: loc.y)); CGWarpMouseCursorPosition(loc); CGAssociateMouseAndMouseCursorPosition(1)
    }

    static func pingDrives(_ volumes: [String]) {
        DispatchQueue.global(qos: .utility).async {
            for v in volumes where FileManager.default.fileExists(atPath: v) {
                try? Date().description.data(using: .utf8)?.write(to: URL(fileURLWithPath: v).appendingPathComponent(".xamphetamine-drivealive"), options: .atomic)
            }
        }
    }

    @Sendable static func fileSize(_ path: String) -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        guard (attrs[.type] as? FileAttributeType) == .typeDirectory else { return attrs[.size] as? UInt64 }
        let walker = FileManager.default.enumerator(atPath: path); var total: UInt64 = 0
        while let f = walker?.nextObject() as? String { total += ((try? FileManager.default.attributesOfItem(atPath: (path as NSString).appendingPathComponent(f)))?[.size] as? UInt64) ?? 0 }
        return total
    }

    @MainActor static func userApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    static func externalVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []).filter {
            let v = try? $0.resourceValues(forKeys: Set(keys)); return v?.volumeIsRootFileSystem != true && v?.volumeIsBrowsable != false
        }
    }
}
