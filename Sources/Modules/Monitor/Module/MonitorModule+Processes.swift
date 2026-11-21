import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
extension MonitorModule {
    func processesCommand(byMemory: Bool) -> ModuleCommand {
        let title = byMemory ? "Top Processes by Memory" : "Top Processes"
        return ModuleCommand(id: byMemory ? "processes-memory" : "processes", title: title,
                             subtitle: byMemory ? "Using the most memory" : "Using the most CPU",
                             icon: .symbol(byMemory ? "memorychip" : "list.number", color),
                             keywords: ["processes", "top", "apps", "kill", "quit", "task manager", "activity monitor",
                                        byMemory ? "memory" : "cpu", byMemory ? "ram" : "usage"] + Self.keywords,
                             action: .liveList(title: title, placeholder: "Search processes…",
                                               live: ModuleLiveList(refreshInterval: 2, didAppear: {}, didDisappear: {})) { [weak self] in
            self?.processCommands(byMemory: byMemory) ?? []
        })
    }

    func processCommands(byMemory: Bool) -> [ModuleCommand] {
        guard let readings else { return [] }
        let rows = readings.topProcesses()
            .sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }
            .prefix(40)
        return rows.map { row in
            let app = NSRunningApplication(processIdentifier: row.pid)
            let cpu = String(format: "%.1f%%", row.cpu)
            let memory = Fmt.memory(row.memory)
            var detail = "PID \(row.pid)\nCPU \(cpu)\nMemory \(memory)"
            if let path = app?.bundleURL?.path ?? Self.executablePath(row.pid) { detail += "\n\n\(path)" }
            let name = row.name
            let pid = row.pid
            let services = self.services
            return ModuleCommand(
                id: "proc-\(pid)", title: name, subtitle: byMemory ? "\(memory) · \(cpu) CPU" : "\(cpu) CPU · \(memory)",
                icon: .fileIcon(app?.bundleURL?.path, fallback: "gearshape", .gray), keywords: ["\(pid)"],
                action: .run {
                    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                        app.activate()
                    } else {
                        services.openActivityMonitor()
                    }
                    return nil
                })
                .accessory(byMemory ? memory : cpu)
                .extraActions([
                    ModuleAction("Quit Process", symbol: "xmark.circle") { Self.quit(pid: pid, name: name, force: false) },
                    ModuleAction("Force Quit Process", symbol: "xmark.octagon") { Self.quit(pid: pid, name: name, force: true) },
                    ModuleAction("Copy Process ID", symbol: "number") {
                        Pasteboard.copy("\(pid)")
                        return "Copied \(pid)"
                    },
                ])
                .detail(detail)
        }
    }

    nonisolated static func quit(pid: pid_t, name: String, force: Bool) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited {
            if force ? app.forceTerminate() : app.terminate() { return force ? "Force quit \(name)" : "Quit \(name)" }
        }
        if kill(pid, force ? SIGKILL : SIGTERM) == 0 { return force ? "Force quit \(name)" : "Quit \(name)" }
        return errno == EPERM ? "\(name) belongs to another user" : "Couldn’t quit \(name)"
    }

    nonisolated static func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
