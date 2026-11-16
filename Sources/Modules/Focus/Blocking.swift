import Foundation
import Synchronization

/// Points blocked sites at this Mac in /etc/hosts during focus sessions.
/// Editing /etc/hosts needs an administrator password, which macOS asks for.
enum WebsiteBlocker {
    private static let queue = DispatchQueue(label: "com.xcast.focus.hosts")
    private static let generation = Mutex(0)

    /// Applies off the main thread; `completion` runs on the main thread for the latest call only.
    static func apply(sites: [String], enabled: Bool, completion: (@MainActor @Sendable (Bool, String?) -> Void)? = nil) {
        queue.async {
            let token = generation.withLock { value in
                value += 1
                return value
            }
            let result = applyBlocking(sites: sites, enabled: enabled)
            Task { @MainActor in
                guard token == generation.withLock({ $0 }) else { return }
                completion?(result.ok, result.message)
            }
        }
    }

    @discardableResult
    static func applyBlocking(sites: [String], enabled: Bool) -> (ok: Bool, message: String?) {
        let hosts = sites.compactMap(HostsFile.normalize)
        let should = enabled && !hosts.isEmpty
        if !should && !HostsFile.markerIsPresent() { return (true, nil) }

        let directory = FocusStorage.directory
        let listURL = directory.appendingPathComponent("blocklist.txt")
        let scriptURL = directory.appendingPathComponent("hosts.sh")
        let body = hosts.flatMap(HostsFile.names).joined(separator: "\n")
        do {
            try body.write(to: listURL, atomically: true, encoding: .utf8)
            try script(enable: should, listPath: listURL.path).write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
        } catch {
            return (false, error.localizedDescription)
        }

        let source = "do shell script \"/bin/bash \" & quoted form of \"\(scriptURL.path)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (false, error.localizedDescription)
        }
        if process.terminationStatus == 0 { return (true, nil) }
        let err = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if err?.localizedCaseInsensitiveContains("cancel") == true || process.terminationStatus == 1 {
            return (false, "macOS needs your password to block those sites.")
        }
        return (false, err?.isEmpty == false ? err : "Couldn't update the block list.")
    }

    private static func script(enable: Bool, listPath: String) -> String {
        let flag = enable ? "1" : "0"
        let quotedList = listPath.replacingOccurrences(of: "\"", with: "\\\"")
        return """
        #!/bin/bash
        set -euo pipefail
        export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
        python3 - "\(flag)" "\(quotedList)" << 'PY'
        import pathlib, sys
        enable = sys.argv[1] == "1"
        markers = [("\(HostsFile.begin)", "\(HostsFile.end)"), ("\(HostsFile.legacyBegin)", "\(HostsFile.legacyEnd)")]
        path = pathlib.Path("/etc/hosts")
        text = path.read_text(encoding="utf-8", errors="replace")
        for begin, end in markers:
            while True:
                a = text.find(begin)
                if a < 0:
                    break
                b = text.find(end, a)
                if b < 0:
                    text = text[:a]
                    break
                b += len(end)
                if b < len(text) and text[b] == "\\n":
                    b += 1
                text = text[:a] + text[b:]
        if enable:
            raw = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")
            hosts = []
            seen = set()
            for line in raw.splitlines():
                host = line.strip().lower()
                if not host or host in seen:
                    continue
                ok = all(c.isalnum() or c in ".-" for c in host) and "." in host and ".." not in host
                if not ok or host in {"localhost"} or host.endswith(".local"):
                    continue
                seen.add(host)
                hosts.append(host)
            if hosts:
                if text and not text.endswith("\\n"):
                    text += "\\n"
                text += markers[0][0] + "\\n"
                text += "# Added by XCast Focus Timer for the current focus session.\\n"
                for host in hosts:
                    text += "127.0.0.1 " + host + "\\n"
                    text += "::1 " + host + "\\n"
                text += markers[0][1] + "\\n"
        path.write_text(text, encoding="utf-8")
        PY
        dscacheutil -flushcache || true
        killall -HUP mDNSResponder || true
        """
    }
}
