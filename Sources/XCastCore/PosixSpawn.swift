import Darwin
import Foundation

public enum PosixSpawnError: Error, LocalizedError, Equatable {
    case missingDirectory(String)
    case failed(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .missingDirectory(let path): "The folder \(path) doesn't exist."
        case .failed(let executable, let code): "Couldn't start \(executable): \(String(cString: strerror(code)))"
        }
    }
}

public struct SpawnedProcess: Sendable {
    public let pid: pid_t
    public let input: Int32
    public let output: Int32
    public let errors: Int32
}

public enum PosixSpawn {
    public struct Request: Sendable {
        public var executable: String
        public var arguments: [String]
        public var environment: [String: String]
        public var directory: String?
        public var detached: Bool
        public var capturesStreams: Bool

        public init(executable: String, arguments: [String], environment: [String: String], directory: String? = nil,
                    detached: Bool = false, capturesStreams: Bool = true) {
            self.executable = executable
            self.arguments = arguments
            self.environment = environment
            self.directory = directory
            self.detached = detached
            self.capturesStreams = capturesStreams
        }
    }

    public static func launch(_ request: Request) throws -> SpawnedProcess {
        if let directory = request.directory {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw PosixSpawnError.missingDirectory(directory)
            }
        }
        var input: [Int32] = [-1, -1]
        var output: [Int32] = [-1, -1]
        var errors: [Int32] = [-1, -1]
        if request.capturesStreams {
            guard pipe(&input) == 0, pipe(&output) == 0, pipe(&errors) == 0 else {
                let code = errno
                [input, output, errors].joined().filter { $0 >= 0 }.forEach { _ = Darwin.close($0) }
                throw PosixSpawnError.failed(request.executable, code)
            }
        }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if request.capturesStreams {
            posix_spawn_file_actions_adddup2(&actions, input[0], 0)
            posix_spawn_file_actions_adddup2(&actions, output[1], 1)
            posix_spawn_file_actions_adddup2(&actions, errors[1], 2)
        } else {
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
            posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
            posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        }
        if let directory = request.directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var defaultSignals = sigset_t()
        sigfillset(&defaultSignals)
        posix_spawnattr_setsigdefault(&attributes, &defaultSignals)
        var noBlockedSignals = sigset_t()
        sigemptyset(&noBlockedSignals)
        posix_spawnattr_setsigmask(&attributes, &noBlockedSignals)
        let flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
            | (request.detached ? POSIX_SPAWN_SETSID : 0)
        posix_spawnattr_setflags(&attributes, Int16(flags))

        var arguments: [UnsafeMutablePointer<CChar>?] = ([request.executable] + request.arguments).map { strdup($0) }
        arguments.append(nil)
        var environment: [UnsafeMutablePointer<CChar>?] = request.environment.map { strdup("\($0.key)=\($0.value)") }
        environment.append(nil)
        defer {
            arguments.forEach { free($0) }
            environment.forEach { free($0) }
        }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, request.executable, &actions, &attributes, arguments, environment)
        if request.capturesStreams {
            Darwin.close(input[0])
            Darwin.close(output[1])
            Darwin.close(errors[1])
        }
        guard status == 0 else {
            if request.capturesStreams {
                Darwin.close(input[1])
                Darwin.close(output[0])
                Darwin.close(errors[0])
            }
            throw PosixSpawnError.failed(request.executable, status)
        }
        return SpawnedProcess(pid: pid, input: input[1], output: output[0], errors: errors[0])
    }
}
