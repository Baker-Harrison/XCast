import Foundation
import IOKit

struct VolumeInfo: Identifiable, Equatable, Sendable {
    let path: String
    let name: String
    let total: UInt64
    let available: UInt64
    let isInternal: Bool
    let isEjectable: Bool
    let isRoot: Bool
    let format: String
    var id: String { path }
    var used: UInt64 { total > available ? total - available : 0 }
    var usage: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct DiskSample: Equatable, Sendable {
    var volumes: [VolumeInfo] = []
    var readRate: Double = 0      // bytes/s
    var writeRate: Double = 0
    var readOps: Double = 0       // ops/s
    var writeOps: Double = 0
    var totalRead: UInt64 = 0     // since boot
    var totalWrite: UInt64 = 0

    func volume(for path: String?) -> VolumeInfo? {
        if let path, let v = volumes.first(where: { $0.path == path }) { return v }
        return volumes.first(where: { $0.isRoot }) ?? volumes.first
    }
}

final class DiskReader {
    private var previous: (read: UInt64, write: UInt64, rops: UInt64, wops: UInt64, time: Date)?
    private var cachedVolumes: [VolumeInfo] = []
    private var lastVolumeScan = Date.distantPast

    func read() -> DiskSample {
        var s = DiskSample()
        if Date().timeIntervalSince(lastVolumeScan) > 5 {
            cachedVolumes = scanVolumes()
            lastVolumeScan = Date()
        }
        s.volumes = cachedVolumes

        var r: UInt64 = 0, w: UInt64 = 0, ro: UInt64 = 0, wo: UInt64 = 0
        IOKitUtil.forEach(matching: "IOBlockStorageDriver") { service in
            guard let stats = IOKitUtil.property(service, "Statistics") as? [String: Any] else { return }
            r += stats.uint64("Bytes (Read)") ?? 0
            w += stats.uint64("Bytes (Write)") ?? 0
            ro += stats.uint64("Operations (Read)") ?? 0
            wo += stats.uint64("Operations (Write)") ?? 0
        }
        let now = Date()
        if let p = previous {
            let dt = now.timeIntervalSince(p.time)
            if dt > 0 {
                s.readRate = r >= p.read ? Double(r - p.read) / dt : 0
                s.writeRate = w >= p.write ? Double(w - p.write) / dt : 0
                s.readOps = ro >= p.rops ? Double(ro - p.rops) / dt : 0
                s.writeOps = wo >= p.wops ? Double(wo - p.wops) / dt : 0
            }
        }
        previous = (r, w, ro, wo, now)
        s.totalRead = r
        s.totalWrite = w
        return s
    }

    /// Forces the next read to rescan mounted volumes (e.g. after mount / eject).
    func invalidateVolumes() { lastVolumeScan = .distantPast }

    private func scanVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsInternalKey,
            .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsRootFileSystemKey,
            .volumeLocalizedFormatDescriptionKey, .volumeIsBrowsableKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var result: [VolumeInfo] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if v.volumeIsBrowsable == false { continue }
            let total = UInt64(v.volumeTotalCapacity ?? 0)
            guard total > 0 else { continue }
            let important = v.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            let available = important ?? UInt64(v.volumeAvailableCapacity ?? 0)
            let isRoot = v.volumeIsRootFileSystem ?? (url.path == "/")
            result.append(VolumeInfo(
                path: url.path,
                name: v.volumeName ?? url.lastPathComponent,
                total: total,
                available: min(available, total),
                isInternal: v.volumeIsInternal ?? false,
                isEjectable: (v.volumeIsEjectable ?? false) || (v.volumeIsRemovable ?? false) || !(v.volumeIsInternal ?? true),
                isRoot: isRoot,
                format: v.volumeLocalizedFormatDescription ?? ""
            ))
        }
        return result.sorted { a, b in
            if a.isRoot != b.isRoot { return a.isRoot }
            if a.isInternal != b.isInternal { return a.isInternal }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}
