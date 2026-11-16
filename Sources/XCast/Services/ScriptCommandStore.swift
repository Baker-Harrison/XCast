import AppKit
import Combine
import XCastCore

/// Loads script commands from the scripts folder and runs them.
@MainActor
final class ScriptCommandStore: ObservableObject {
    @Published private(set) var commands: [ScriptCommand] = []
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var directory: URL {
        URL(fileURLWithPath: (settings.scriptDirectoryPath as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// Creates the folder with a sample script the first time.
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
            let found = ScriptCommandStore.scan(dir)
            Task { @MainActor in self?.commands = found }
        }
    }

    nonisolated private static func scan(_ dir: URL) -> [ScriptCommand] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var commands: [ScriptCommand] = []
        for case let url as URL in enumerator {
            if enumerator.level > 3 { enumerator.skipDescendants(); continue }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, (values.fileSize ?? 0) < 1_000_000,
                  let contents = try? String(contentsOf: url, encoding: .utf8),
                  let command = ScriptCommandParser.parse(contents: contents, path: url.path) else { continue }
            commands.append(command)
        }
        return commands.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func run(_ command: ScriptCommand, arguments: [String], completion: @escaping @MainActor @Sendable (ProcessRunner.Output) -> Void) {
        let isExecutable = FileManager.default.isExecutableFile(atPath: command.path)
        let commandLine = ScriptCommandParser.commandLine(for: command, isExecutable: isExecutable, arguments: arguments)
        let scriptDir = URL(fileURLWithPath: command.path).deletingLastPathComponent()
        let cwd: URL
        if let custom = command.currentDirectoryPath {
            let expanded = (custom as NSString).expandingTildeInPath
            cwd = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : scriptDir.appendingPathComponent(expanded)
        } else {
            cwd = scriptDir
        }
        ProcessRunner.run(commandLine, currentDirectory: cwd, completion: completion)
    }
}
