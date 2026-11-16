import Foundation

/// Runs external processes off the main thread.
enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let output: String
        var succeeded: Bool { status == 0 }
    }

    static func run(_ commandLine: [String],
                    currentDirectory: URL? = nil,
                    completion: @escaping @MainActor @Sendable (Output) -> Void) {
        guard let executable = commandLine.first else {
            Task { @MainActor in completion(Output(status: -1, output: "Empty command")) }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = Array(commandLine.dropFirst())
            if let currentDirectory { process.currentDirectoryURL = currentDirectory }

            var environment = ProcessInfo.processInfo.environment
            let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            environment["PATH"] = (extraPaths + [environment["PATH"] ?? ""]).joined(separator: ":")
            environment["XCAST"] = "1"
            process.environment = environment

            // stdout and stderr share one pipe so reading can't deadlock.
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice

            let result: Output
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                result = Output(status: process.terminationStatus,
                                output: String(decoding: data, as: UTF8.self))
            } catch {
                result = Output(status: -1, output: error.localizedDescription)
            }
            Task { @MainActor in completion(result) }
        }
    }

    /// Runs an AppleScript through `osascript`.
    static func appleScript(_ source: String, completion: @escaping @MainActor @Sendable (Output) -> Void = { _ in }) {
        run(["/usr/bin/osascript", "-e", source], completion: completion)
    }
}
