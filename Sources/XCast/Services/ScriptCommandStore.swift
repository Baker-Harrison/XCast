import AppKit
import Combine
import Foundation
import XCastCore
import XCastKit

enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let output: String
        var succeeded: Bool { status == 0 }
        var timedOut: Bool { status == ProcessRunner.timeoutStatus }
        var failureSummary: String { timedOut ? "Timed out after \(Int(ProcessRunner.defaultTimeout))s and was stopped" : "Script exited with code \(status)" }
    }

    static let timeoutStatus: Int32 = -2
    static let defaultTimeout: TimeInterval = 60

    static func run(_ commandLine: [String], currentDirectory: URL? = nil, timeout: TimeInterval = defaultTimeout,
                    completion: @escaping @MainActor @Sendable (Output) -> Void) {
        guard let executable = commandLine.first else {
            Task { @MainActor in completion(Output(status: -1, output: "Empty command")) }; return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = (["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin", env["PATH"] ?? ""]).joined(separator: ":")
            env["XCAST"] = "1"
            let result: Output
            do {
                let c = try Subprocess.capture(executable, arguments: Array(commandLine.dropFirst()), directory: currentDirectory,
                                               environment: env, timeout: timeout, mergeStandardError: true, ignoreStandardInput: true, outputLimit: 2_000_000)
                result = Output(status: c.timedOut ? timeoutStatus : c.status, output: String(decoding: c.data, as: UTF8.self))
            } catch { result = Output(status: -1, output: error.localizedDescription) }
            Task { @MainActor in completion(result) }
        }
    }

    static func appleScript(_ source: String, completion: @escaping @MainActor @Sendable (Output) -> Void = { _ in }) {
        run(["/usr/bin/osascript", "-e", source], completion: completion)
    }
}

@MainActor
final class ScriptCommandStore: ObservableObject {
    @Published private(set) var commands: [ScriptCommand] = []
    private let settings: AppSettings
    init(settings: AppSettings) { self.settings = settings }

    var directory: URL { URL(fileURLWithPath: (settings.scriptDirectoryPath as NSString).expandingTildeInPath, isDirectory: true) }

    func prepareDirectory() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: directory.path) else { return }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let sample = directory.appendingPathComponent("say-hello.sh")
        if (try? ScriptCommandParser.sampleScript.write(to: sample, atomically: true, encoding: .utf8)) != nil {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sample.path)
        }
    }

    func reload() {
        let dir = directory
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Self.scan(dir)
            Task { @MainActor in self?.commands = found }
        }
    }

    nonisolated private static func scan(_ dir: URL) -> [ScriptCommand] {
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [ScriptCommand] = []
        for case let url as URL in enumerator {
            if enumerator.level > 3 { enumerator.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true, (v.fileSize ?? 0) < 1_000_000,
                  let text = try? String(contentsOf: url, encoding: .utf8), let cmd = ScriptCommandParser.parse(contents: text, path: url.path) else { continue }
            out.append(cmd)
        }
        return out.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func run(_ command: ScriptCommand, arguments: [String], completion: @escaping @MainActor @Sendable (ProcessRunner.Output) -> Void) {
        let cmdLine = ScriptCommandParser.commandLine(for: command, isExecutable: FileManager.default.isExecutableFile(atPath: command.path), arguments: arguments)
        let scriptDir = URL(fileURLWithPath: command.path).deletingLastPathComponent()
        let cwd: URL = command.currentDirectoryPath.map {
            let expanded = ($0 as NSString).expandingTildeInPath
            return expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : scriptDir.appendingPathComponent(expanded)
        } ?? scriptDir
        ProcessRunner.run(cmdLine, currentDirectory: cwd, completion: completion)
    }
}
