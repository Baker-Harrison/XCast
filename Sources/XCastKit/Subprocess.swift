import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

public enum Subprocess {
    public struct Output: Sendable {
        public let status: Int32
        public let data: Data
        public let timedOut: Bool
    }

    public static func capture(_ executable: String, arguments: [String], directory: URL? = nil,
                               environment: [String: String]? = nil, timeout: TimeInterval,
                               mergeStandardError: Bool = false, ignoreStandardInput: Bool = false,
                               outputLimit: Int? = nil) throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = mergeStandardError ? pipe as Any : FileHandle.nullDevice
        if ignoreStandardInput { process.standardInput = FileHandle.nullDevice }
        try process.run()

        let handle = pipe.fileHandleForReading
        defer { try? handle.close() }
        let deadline = ContinuousClock.now + .seconds(max(0, timeout))
        var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 32768)
        var eof = false
        while !eof || process.isRunning {
            if ContinuousClock.now >= deadline {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                return Output(status: -1, data: data, timedOut: true)
            }
            if eof { usleep(1000); continue }
            let ready = poll(&descriptor, 1, 10)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw POSIXError(.EIO) }
            let count = read(handle.fileDescriptor, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw POSIXError(.EIO) }
            eof = count == 0
            let remaining = max(0, outputLimit ?? Int.max) - data.count
            data.append(contentsOf: buffer.prefix(min(count, remaining)))
        }
        return Output(status: process.terminationStatus, data: data, timedOut: false)
    }
}

@MainActor
public enum FileDialogs {
    public static func chooseFolder(initial: URL? = nil, title: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let initial { panel.directoryURL = initial }
        if let title { panel.title = title }
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func chooseFile(types: [UTType] = [], initial: URL? = nil, title: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if !types.isEmpty { panel.allowedContentTypes = types }
        if let initial { panel.directoryURL = initial }
        if let title { panel.title = title }
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func saveFile(name: String, types: [UTType] = [], directory: URL? = nil) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if !types.isEmpty { panel.allowedContentTypes = types }
        if let directory { panel.directoryURL = directory }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

public enum XCastFormat {
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    public static func durationMinutes(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m >= 60 { return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
        return "\(m)m"
    }
}
