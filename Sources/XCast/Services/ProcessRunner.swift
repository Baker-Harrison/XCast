import Foundation
import Synchronization

enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let output: String
        var succeeded: Bool { status == 0 }
        var timedOut: Bool { status == ProcessRunner.timeoutStatus }
        var failureSummary: String {
            timedOut ? "Timed out after \(Int(ProcessRunner.defaultTimeout))s and was stopped" : "Script exited with code \(status)"
        }
    }

    static let timeoutStatus: Int32 = -2
    static let defaultTimeout: TimeInterval = 60

    static func run(_ commandLine: [String],
                    currentDirectory: URL? = nil,
                    timeout: TimeInterval = ProcessRunner.defaultTimeout,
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

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice

            let result: Output
            do {
                try process.run()
                let timedOut = Mutex(false)
                let deadline = DispatchWorkItem {
                    guard process.isRunning else { return }
                    timedOut.withLock { $0 = true }
                    process.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
                let data = readCapped(pipe.fileHandleForReading, limit: 2_000_000)
                process.waitUntilExit()
                deadline.cancel()
                let didTimeOut = timedOut.withLock { $0 }
                result = Output(status: didTimeOut ? timeoutStatus : process.terminationStatus,
                                output: String(decoding: data, as: UTF8.self))
            } catch {
                result = Output(status: -1, output: error.localizedDescription)
            }
            Task { @MainActor in completion(result) }
        }
    }

    private static func readCapped(_ handle: FileHandle, limit: Int) -> Data {
        var collected = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            if collected.count < limit {
                collected.append(chunk.prefix(limit - collected.count))
            }
        }
        return collected
    }

    static func appleScript(_ source: String, completion: @escaping @MainActor @Sendable (Output) -> Void = { _ in }) {
        run(["/usr/bin/osascript", "-e", source], completion: completion)
    }
}
