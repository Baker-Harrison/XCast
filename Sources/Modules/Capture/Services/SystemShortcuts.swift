import Foundation

enum SystemShortcuts {
    private static let entries: [(Int, Int, Int, Int)] = [
        (28, 51, 20, 1_179_648),
        (30, 52, 21, 1_179_648),
        (184, 53, 23, 1_179_648),
    ]

    static func apply(takeOver: Bool) {
        DispatchQueue.global(qos: .utility).async {
            let key = "AppleSymbolicHotKeys"
            let domain = "com.apple.symbolichotkeys" as CFString
            var dict = (CFPreferencesCopyAppValue(key as CFString, domain) as? [String: Any]) ?? [:]
            var changed = false
            for (id, ascii, code, mods) in entries {
                let enabled = !takeOver
                if ((dict["\(id)"] as? [String: Any])?["enabled"] as? Bool ?? true) == enabled { continue }
                dict["\(id)"] = [
                    "enabled": enabled,
                    "value": ["parameters": [ascii, code, mods], "type": "standard"],
                ] as [String: Any]
                changed = true
            }
            guard changed else { return }
            CFPreferencesSetAppValue(key as CFString, dict as CFDictionary, domain)
            CFPreferencesAppSynchronize(domain)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
            p.arguments = ["-u"]
            try? p.run()
            p.waitUntilExit()
        }
    }
}
