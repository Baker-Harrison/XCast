import Foundation
import Synchronization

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

        let timedOut = Mutex(false)
        let deadline = DispatchWorkItem {
            guard process.isRunning else { return }
            timedOut.withLock { $0 = true }
            process.terminate()
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
        defer { deadline.cancel() }

        let handle = pipe.fileHandleForReading
        var data = Data()
        if let outputLimit {
            let limit = max(0, outputLimit)
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                if data.count < limit { data.append(chunk.prefix(limit - data.count)) }
            }
        } else {
            data = handle.readDataToEndOfFile()
        }
        process.waitUntilExit()
        return Output(status: process.terminationStatus, data: data, timedOut: timedOut.withLock { $0 })
    }
}
