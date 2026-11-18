import Foundation
import Synchronization
import XCastKit

final class LineAccumulator: Sendable {
    private let buffer = Mutex(Data())

    func append(_ data: Data) -> [String] {
        buffer.withLock { buffer in
            buffer.append(data)
            var lines: [String] = []
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                lines.append(String(decoding: line, as: UTF8.self))
                buffer.removeSubrange(buffer.startIndex...newline)
            }
            return lines
        }
    }

    func remainder() -> String {
        buffer.withLock { buffer in
            defer { buffer.removeAll() }
            return String(decoding: buffer, as: UTF8.self)
        }
    }
}

enum AgentProcessError: LocalizedError {
    case missingExecutable(String)

    var errorDescription: String? {
        switch self {
        case .missingExecutable(let path): "Claude Code isn't installed at \(path). Install it, then try again."
        }
    }
}

@MainActor
final class AgentProcess {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errors = Pipe()
    private let lines = LineAccumulator()
    private var errorTail: [String] = []
    private(set) var isAlive = false
    var onLine: (String) -> Void = { _ in }
    var onExit: (Int32, String) -> Void = { _, _ in }

    private static let ignoreBrokenPipes: Void = { signal(SIGPIPE, SIG_IGN) }()

    init(commandLine: AgentCommandLine, folder: String) {
        process.executableURL = URL(fileURLWithPath: commandLine.executable)
        process.arguments = commandLine.arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        process.environment = AgentProcessEnvironment.current
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
    }

    func start() throws {
        _ = Self.ignoreBrokenPipes
        guard let path = process.executableURL?.path, FileManager.default.isExecutableFile(atPath: path) else {
            throw AgentProcessError.missingExecutable(process.executableURL?.path ?? "claude")
        }
        let accumulator = lines
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let ready = accumulator.append(data)
            guard !ready.isEmpty else { return }
            MainThread.fromAnyThread { ready.forEach { self?.onLine($0) } }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            MainThread.fromAnyThread { self?.recordError(text) }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            MainThread.fromAnyThread { self?.finish(status) }
        }
        try process.run()
        isAlive = true
    }

    private func recordError(_ text: String) {
        errorTail.append(contentsOf: text.split(separator: "\n").map(String.init))
        if errorTail.count > 20 { errorTail.removeFirst(errorTail.count - 20) }
    }

    private func finish(_ status: Int32) {
        guard isAlive else { return }
        isAlive = false
        let rest = lines.remainder()
        if !rest.isEmpty { onLine(rest) }
        output.fileHandleForReading.readabilityHandler = nil
        errors.fileHandleForReading.readabilityHandler = nil
        onExit(status, errorTail.joined(separator: "\n"))
    }

    @discardableResult
    func send(_ message: JSONValue) -> Bool {
        guard isAlive, let data = (message.jsonLine + "\n").data(using: .utf8) else { return false }
        do {
            try input.fileHandleForWriting.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    func terminate() {
        guard isAlive else { return }
        try? input.fileHandleForWriting.close()
        process.terminate()
    }
}
