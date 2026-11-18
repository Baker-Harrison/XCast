import Darwin
import Foundation
import Synchronization

final class HostedProcess: Sendable {
    private static let drainGraceSeconds: TimeInterval = 1
    private static let killAfterSeconds: TimeInterval = 5
    private static let errorTailLines = 20

    private let pid: pid_t
    private let input: Mutex<Int32?>
    private let finished = Mutex(false)

    private init(pid: pid_t, input: Int32) {
        self.pid = pid
        self.input = Mutex(input)
    }

    static func start(_ spec: HostedProcessSpec, onOutput: @escaping @Sendable (String) -> Void,
                      onExit: @escaping @Sendable (Int32, String) -> Void) throws -> HostedProcess {
        let spawned = try PosixSpawn.launch(.init(executable: spec.executable, arguments: spec.arguments,
                                                  environment: spec.environment, directory: spec.folder))
        let process = HostedProcess(pid: spawned.pid, input: spawned.input)
        Thread.detachNewThread {
            process.pump(output: spawned.output, errors: spawned.errors, onOutput: onOutput, onExit: onExit)
        }
        return process
    }

    func write(_ data: Data) -> Bool {
        input.withLock { descriptor in
            guard let descriptor else { return false }
            return FileDescriptorIO.writeAll(descriptor, data)
        }
    }

    func terminate() {
        guard !finished.withLock({ $0 }) else { return }
        kill(pid, SIGTERM)
        closeInput()
        let pid = self.pid
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.killAfterSeconds) { [self] in
            if !finished.withLock({ $0 }) { kill(pid, SIGKILL) }
        }
    }

    private func closeInput() {
        input.withLock { descriptor in
            if let open = descriptor { Darwin.close(open) }
            descriptor = nil
        }
    }

    private func pump(output: Int32, errors: Int32, onOutput: @Sendable (String) -> Void,
                      onExit: @Sendable (Int32, String) -> Void) {
        let outputLines = LineAccumulator()
        let errorLines = LineAccumulator()
        var errorTail: [String] = []
        var open: [Int32] = [output, errors]
        var status: Int32?
        var exitedAt: Date?
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            if status == nil, let code = reap() {
                status = code
                exitedAt = Date()
            }
            if let exitedAt, Date().timeIntervalSince(exitedAt) > Self.drainGraceSeconds { break }
            if open.isEmpty {
                if status != nil { break }
                usleep(100_000)
                continue
            }
            var requests = open.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            guard poll(&requests, nfds_t(requests.count), 200) > 0 else { continue }
            for request in requests where request.revents != 0 {
                let count = read(request.fd, &buffer, buffer.count)
                if count > 0 {
                    let data = Data(buffer[0..<count])
                    if request.fd == output {
                        outputLines.append(data).forEach(onOutput)
                    } else {
                        errorTail.append(contentsOf: errorLines.append(data))
                    }
                } else if count == 0 || (errno != EINTR && errno != EAGAIN) {
                    Darwin.close(request.fd)
                    open.removeAll { $0 == request.fd }
                }
            }
            if errorTail.count > Self.errorTailLines { errorTail.removeFirst(errorTail.count - Self.errorTailLines) }
        }
        open.forEach { Darwin.close($0) }
        let finalStatus = status ?? waitBlocking()
        let rest = outputLines.remainder()
        if !rest.isEmpty { onOutput(rest) }
        let errorRest = errorLines.remainder()
        if !errorRest.isEmpty { errorTail.append(errorRest) }
        finished.withLock { $0 = true }
        closeInput()
        onExit(finalStatus, errorTail.suffix(Self.errorTailLines).joined(separator: "\n"))
    }

    private func reap() -> Int32? {
        var raw: Int32 = 0
        return waitpid(pid, &raw, WNOHANG) == pid ? Self.decode(raw) : nil
    }

    private func waitBlocking() -> Int32 {
        var raw: Int32 = 0
        while waitpid(pid, &raw, 0) < 0 {
            if errno != EINTR { return -1 }
        }
        return Self.decode(raw)
    }

    private static func decode(_ raw: Int32) -> Int32 {
        let signal = raw & 0x7f
        return signal == 0 ? (raw >> 8) & 0xff : 128 + signal
    }
}
