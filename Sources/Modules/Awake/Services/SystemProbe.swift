import AppKit
import CoreAudio
import CoreWLAN
import IOKit
import IOKit.ps

struct TriggerReadingsSnapshot: Sendable {
    var now = Date()
    var power = PowerReading(onAC: true, batteryPercent: nil)
    var runningBundleIDs: Set<String> = []
    var externalDisplay = false
    var ssid: String?
    var audioPlaying = false
    var usbDevices: [String] = []
}

@MainActor
final class SnapshotReadings: TriggerReadings {
    private let s: TriggerReadingsSnapshot
    init(_ snapshot: TriggerReadingsSnapshot) { s = snapshot }
    var now: Date { s.now }
    var power: PowerReading { s.power }
    var runningBundleIDs: Set<String> { s.runningBundleIDs }
    var externalDisplay: Bool { s.externalDisplay }
    var ssid: String? { s.ssid }
    var audioPlaying: Bool { s.audioPlaying }
    var usbDevices: [String] { s.usbDevices }
}

enum SystemProbe {
    static func probe(needed: Set<ConditionType>, runningBundleIDs: Set<String>) -> TriggerReadingsSnapshot {
        TriggerReadingsSnapshot(
            now: Date(),
            power: needed.contains(.powerAdapter) || needed.contains(.batteryAbove) ? power() : PowerReading(onAC: true, batteryPercent: nil),
            runningBundleIDs: runningBundleIDs,
            externalDisplay: needed.contains(.externalDisplay) ? hasExternalDisplay() : false,
            ssid: needed.contains(.wifi) ? currentSSID() : nil,
            audioPlaying: needed.contains(.audioPlaying) ? isAudioPlaying() : false,
            usbDevices: needed.contains(.usbDevice) ? usbDeviceNames() : []
        )
    }

    static func power() -> PowerReading {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return PowerReading(onAC: true, batteryPercent: nil) }
        let providing = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        var percent: Int?
        let list = (IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as NSArray?) as [AnyObject]? ?? []
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps as CFTypeRef)?.takeUnretainedValue() as? [String: Any],
                  desc["Type"] as? String == "InternalBattery",
                  let cur = desc["Current Capacity"] as? Int,
                  let max = desc["Max Capacity"] as? Int, max > 0 else { continue }
            percent = cur * 100 / max
        }
        return PowerReading(onAC: providing != "Battery Power", batteryPercent: percent)
    }

    static func hasExternalDisplay() -> Bool {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    static func currentSSID() -> String? {
        CWWiFiClient.shared().interface()?.ssid()
    }

    static func isAudioPlaying() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    static func usbDeviceNames() -> [String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names = Set<String>()
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            if let name = IORegistryEntryCreateCFProperty(service, "USB Product Name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String {
                names.insert(name)
            }
            IOObjectRelease(service)
        }
        return names.sorted()
    }

    static func idleSeconds() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    static func nudgeCursor() {
        PowerAssertion.declareUserActivity()
        guard let location = CGEvent(source: nil)?.location else { return }
        CGWarpMouseCursorPosition(CGPoint(x: location.x + 1, y: location.y))
        CGWarpMouseCursorPosition(location)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    @Sendable static func fileSize(_ path: String) -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        guard (attrs[.type] as? FileAttributeType) == .typeDirectory else { return attrs[.size] as? UInt64 }
        let walker = FileManager.default.enumerator(atPath: path)
        var total: UInt64 = 0
        while let file = walker?.nextObject() as? String {
            let attributes = try? FileManager.default.attributesOfItem(atPath: (path as NSString).appendingPathComponent(file))
            total += (attributes?[.size] as? UInt64) ?? 0
        }
        return total
    }

    @MainActor
    static func userApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    static func appName(forBundleID id: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func externalVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.filter { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return v?.volumeIsRootFileSystem != true && v?.volumeIsBrowsable != false
        }
    }
}

@MainActor
final class ProbeContext: TriggerReadings {
    let now = Date()
    lazy var power = SystemProbe.power()
    lazy var runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    lazy var externalDisplay = SystemProbe.hasExternalDisplay()
    lazy var ssid = SystemProbe.currentSSID()
    lazy var audioPlaying = SystemProbe.isAudioPlaying()
    lazy var usbDevices = SystemProbe.usbDeviceNames()
}
