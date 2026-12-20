import Darwin
import Foundation
import XCastKit

struct ProcessRow: Identifiable, Equatable, Sendable { let pid: pid_t, name: String, cpu: Double, memory: UInt64; var id: pid_t { pid } }

actor ProcessReader {
    private var previousTimes: [pid_t: UInt64] = [:], previousStamp: UInt64 = 0, names: [pid_t: String] = [:]
    private let ticksToNanos: Double

    init() { var tb = mach_timebase_info(); mach_timebase_info(&tb); ticksToNanos = tb.denom == 0 ? 1 : Double(tb.numer) / Double(tb.denom) }

    func sample() async -> [ProcessRow] {
        if previousStamp == 0 { _ = measure(); try? await Task.sleep(for: .milliseconds(250)) }
        return measure()
    }

    private func measure() -> [ProcessRow] {
        let now = mach_absolute_time(), elapsedNanos = previousStamp > 0 ? Double(now - previousStamp) * ticksToNanos : 0
        var rows: [ProcessRow] = [], nextTimes: [pid_t: UInt64] = [:]
        let capacity = Int(proc_listallpids(nil, 0))
        guard capacity > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: capacity + 64)
        let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        for pid in pids.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.stride) where pid > 0 {
            var info = rusage_info_v4()
            guard withUnsafeMutablePointer(to: &info, { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }) == 0 else { continue }
            let time = info.ri_user_time + info.ri_system_time; nextTimes[pid] = time
            let cpu = previousTimes[pid].flatMap { elapsedNanos > 0 && time >= $0 ? Double(time - $0) * ticksToNanos / elapsedNanos * 100 : nil } ?? 0
            let name = names[pid] ?? { let n = Self.executablePath(pid).map { ($0 as NSString).lastPathComponent } ?? "Process \(pid)"; names[pid] = n; return n }()
            rows.append(ProcessRow(pid: pid, name: name, cpu: cpu, memory: info.ri_phys_footprint))
        }
        previousTimes = nextTimes; previousStamp = now; names = names.filter { nextTimes[$0.key] != nil }
        return rows
    }

    nonisolated static func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(nulTerminated: buf) : nil
    }
}
