import Foundation
import XCastKit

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
            var environment = ProcessInfo.processInfo.environment
            let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            environment["PATH"] = (extraPaths + [environment["PATH"] ?? ""]).joined(separator: ":")
            environment["XCAST"] = "1"
            let result: Output
            do {
                let captured = try Subprocess.capture(executable, arguments: Array(commandLine.dropFirst()),
                                                      directory: currentDirectory, environment: environment, timeout: timeout,
                                                      mergeStandardError: true, ignoreStandardInput: true, outputLimit: 2_000_000)
                result = Output(status: captured.timedOut ? timeoutStatus : captured.status,
                                output: String(decoding: captured.data, as: UTF8.self))
            } catch {
                result = Output(status: -1, output: error.localizedDescription)
            }
            Task { @MainActor in completion(result) }
        }
    }

    static func appleScript(_ source: String, completion: @escaping @MainActor @Sendable (Output) -> Void = { _ in }) {
        run(["/usr/bin/osascript", "-e", source], completion: completion)
    }
}
