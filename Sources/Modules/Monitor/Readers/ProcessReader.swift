import Foundation
import XCastKit
import Darwin

struct ProcessRow: Identifiable, Equatable, Sendable {
    let pid: pid_t
    let name: String
    let cpu: Double        // percent of one core (may exceed 100)
    let memory: UInt64     // bytes
    var id: pid_t { pid }
}

/// Samples every process. Processes we own are measured precisely via
/// proc_pid_rusage; others (root / system daemons) come from `ps`.
final class ProcessReader {
    private var previousTimes: [pid_t: UInt64] = [:]
    private var previousStamp: UInt64 = 0
    private var names: [pid_t: String] = [:]
    private let ticksToNanos: Double

    init() {
        var tb = mach_timebase_info()
        mach_timebase_info(&tb)
        ticksToNanos = tb.denom == 0 ? 1 : Double(tb.numer) / Double(tb.denom)
    }

    func sample() -> [ProcessRow] {
        let now = mach_absolute_time()
        let elapsedNanos = previousStamp > 0 ? Double(now - previousStamp) * ticksToNanos : 0

        var rows: [pid_t: ProcessRow] = [:]
        var nextTimes: [pid_t: UInt64] = [:]

        // 1. Everything visible to ps.
        if let out = Shell.run("/bin/ps", ["-Aceo", "pid=,pcpu=,rss=,comm="], timeout: 3) {
            for line in out.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard parts.count == 4, let pid = pid_t(parts[0]), pid > 0 else { continue }
                let cpu = Double(parts[1]) ?? 0
                let rss = (UInt64(parts[2]) ?? 0) * 1024
                rows[pid] = ProcessRow(pid: pid, name: String(parts[3]), cpu: cpu, memory: rss)
            }
        }

        // 2. Refine with precise numbers where we're allowed.
        for (pid, row) in rows {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            } == 0
            guard ok else { continue }
            let time = info.ri_user_time + info.ri_system_time
            nextTimes[pid] = time
            var cpu = row.cpu
            if let prev = previousTimes[pid], elapsedNanos > 0, time >= prev {
                cpu = Double(time - prev) * ticksToNanos / elapsedNanos * 100
            }
            rows[pid] = ProcessRow(pid: pid, name: displayName(pid, fallback: row.name), cpu: cpu, memory: info.ri_phys_footprint)
        }

        previousTimes = nextTimes
        previousStamp = now
        names = names.filter { rows[$0.key] != nil }
        return Array(rows.values)
    }

    private func displayName(_ pid: pid_t, fallback: String) -> String {
        if let n = names[pid] { return n }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        var name = fallback
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
            let path = String(nulTerminated: buf)
            // Prefer the app bundle name for main app executables.
            if let range = path.range(of: ".app/Contents/MacOS/") {
                let bundle = path[..<range.lowerBound]
                let appName = (String(bundle) as NSString).lastPathComponent
                let exe = (path as NSString).lastPathComponent
                name = exe == appName ? appName : exe
            } else {
                name = (path as NSString).lastPathComponent
            }
        }
        names[pid] = name
        return name
    }
}
