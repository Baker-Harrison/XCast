import Foundation
import XCastKit

@MainActor
final class WebsiteBlocker {
    typealias Apply = @Sendable ([String], Bool) -> String?
    private let change: Apply
    private var pending: Task<String?, Never>?
    private var lastError: String?
    private var revision = 0

    init(change: @escaping Apply = WebsiteBlocker.update) { self.change = change }

    func apply(sites: [String], enabled: Bool, completion: (@MainActor (Bool, String?) -> Void)? = nil) {
        revision += 1
        let token = revision
        let previous = pending
        previous?.cancel()
        let work = Task.detached(priority: .userInitiated) { [change] () -> String? in
            _ = await previous?.value
            guard !Task.isCancelled else { return nil }
            return change(sites, enabled)
        }
        pending = work
        Task { [weak self] in
            let error = await work.value
            guard let self, revision == token else { return }
            self.lastError = error
            self.pending = nil
            completion?(error == nil, error)
        }
    }

    func finish() async -> String? {
        if let pending { return await pending.value }
        return lastError
    }

    nonisolated private static func update(_ sites: [String], _ enabled: Bool) -> String? {
        do {
            let original = try String(contentsOfFile: "/etc/hosts", encoding: .utf8)
            let updated = try HostsFile.updated(original, sites: sites, enabled: enabled)
            guard !original.utf8.elementsEqual(updated.utf8) else { return nil }
            let command = """
            set -eu
            file=/etc/hosts
            tmp=$(/usr/bin/mktemp /etc/.xcast.XXXXXXXX)
            trap 'rm -f "$tmp"' EXIT
            /bin/cp -p "$file" "$tmp"
            printf %s '\(Data(updated.utf8).base64EncodedString())' | /usr/bin/base64 -D > "$tmp"
            printf %s '\(Data(original.utf8).base64EncodedString())' | /usr/bin/base64 -D | /usr/bin/cmp -s - "$file"
            /bin/mv -f "$tmp" "$file"
            /usr/bin/dscacheutil -flushcache || true
            /usr/bin/killall -HUP mDNSResponder || true
            """
            let script = "on run argv\n do shell script (item 1 of argv) with administrator privileges\nend run"
            let result = try Subprocess.capture("/usr/bin/osascript", arguments: ["-e", script, command], timeout: 30)
            if result.status == 0 && !result.timedOut { return nil }
        } catch is HostsFile.UpdateError {
            return "The Focus markers in /etc/hosts are incomplete. No changes were made."
        } catch {}
        return enabled ? "Could not update website blocking." : "Websites may still be blocked. Retry removal in Focus settings."
    }
}
