import Foundation
import XCastKit
import Darwin

struct ProcessRow: Identifiable, Equatable, Sendable {
    let pid: pid_t
    let name: String
    let cpu: Double
    let memory: UInt64
    var id: pid_t { pid }
}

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
        if previousStamp == 0 {
            _ = measure()
            usleep(250_000)
        }
        return measure()
    }

    private func measure() -> [ProcessRow] {
        let now = mach_absolute_time()
        let elapsedNanos = previousStamp > 0 ? Double(now - previousStamp) * ticksToNanos : 0
        var rows: [ProcessRow] = []
        var nextTimes: [pid_t: UInt64] = [:]

        for pid in Self.allPIDs() where pid > 0 {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            } == 0
            guard ok else { continue }
            let time = info.ri_user_time + info.ri_system_time
            nextTimes[pid] = time
            var cpu = 0.0
            if let prev = previousTimes[pid], elapsedNanos > 0, time >= prev {
                cpu = Double(time - prev) * ticksToNanos / elapsedNanos * 100
            }
            rows.append(ProcessRow(pid: pid, name: displayName(pid, fallback: "Process \(pid)"), cpu: cpu, memory: info.ri_phys_footprint))
        }

        previousTimes = nextTimes
        previousStamp = now
        let live = Set(nextTimes.keys)
        names = names.filter { live.contains($0.key) }
        return rows
    }

    private static func allPIDs() -> [pid_t] {
        let capacity = Int(proc_listallpids(nil, 0))
        guard capacity > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: capacity + 64)
        let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard bytes > 0 else { return [] }
        return Array(pids.prefix(Int(bytes) / MemoryLayout<pid_t>.stride))
    }

    private func displayName(_ pid: pid_t, fallback: String) -> String {
        if let n = names[pid] { return n }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        var name = fallback
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
            let path = String(nulTerminated: buf)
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
