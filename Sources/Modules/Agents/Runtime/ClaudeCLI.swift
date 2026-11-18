import Foundation

public enum ClaudeCLI {
    static func candidates(home: String = NSHomeDirectory()) -> [String] {
        ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
         "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude", "/usr/bin/claude"]
    }

    public static func locate(override: String) -> String? {
        let custom = (override as NSString).expandingTildeInPath
        if !custom.isEmpty, FileManager.default.isExecutableFile(atPath: custom) { return custom }
        return candidates().first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    struct Output: Sendable {
        let status: Int32
        let text: String
    }

    static func run(_ executable: String, _ arguments: [String], in folder: String? = nil,
                    timeout: TimeInterval = 60) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.environment = AgentProcessEnvironment.current
                if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = Pipe()
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: Output(status: -1, text: error.localizedDescription))
                    return
                }
                let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()
                continuation.resume(returning: Output(status: process.terminationStatus, text: String(decoding: data, as: UTF8.self)))
            }
        }
    }

    static func isLoggedIn(_ executable: String) async -> Bool? {
        let output = await run(executable, ["auth", "status"], timeout: 15)
        guard let json = JSONValue.parse(output.text) else { return nil }
        return json["loggedIn"]?.bool
    }

    static func generateTitle(_ executable: String, model: String, prompt: String, folder: String) async -> String? {
        let instruction = "Write a 3 to 6 word title for a coding task. Reply with the title only, no quotes.\n\nTask:\n" + String(prompt.prefix(2000))
        let output = await run(executable, ["-p", "--model", model, "--effort", "low", "--tools", "", "--no-session-persistence",
                                            "--output-format", "text", instruction], in: folder, timeout: 60)
        guard output.status == 0 else { return nil }
        return AgentTitle.cleaned(generated: output.text)
    }
}

enum AgentProcessEnvironment {
    static var current: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        environment["PATH"] = (extra + [environment["PATH"] ?? ""]).joined(separator: ":")
        for key in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "ANTHROPIC_API_KEY"] { environment[key] = nil }
        return environment
    }
}
