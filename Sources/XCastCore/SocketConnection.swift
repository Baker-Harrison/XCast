import Darwin
import Foundation
import Synchronization

public final class SocketConnection: Sendable {
    public enum Read: Sendable, Equatable {
        case line(String)
        case timedOut
        case closed
    }

    private static let sendTimeoutSeconds = 10

    private let descriptor: Int32
    private let isOpen = Mutex(true)
    private let lines = LineAccumulator()
    private let queued = Mutex<[String]>([])

    public init(descriptor: Int32) {
        self.descriptor = descriptor
        var enabled: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: Self.sendTimeoutSeconds, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    public var isConnected: Bool { isOpen.withLock { $0 } }

    @discardableResult
    public func send(_ data: Data) -> Bool {
        isOpen.withLock { open in
            guard open else { return false }
            guard FileDescriptorIO.writeAll(descriptor, data) else {
                open = false
                Darwin.shutdown(descriptor, SHUT_RDWR)
                Darwin.close(descriptor)
                return false
            }
            return true
        }
    }

    public func close() {
        isOpen.withLock { open in
            guard open else { return }
            open = false
            Darwin.shutdown(descriptor, SHUT_RDWR)
            Darwin.close(descriptor)
        }
    }

    public func readLine(timeout: TimeInterval) -> Read {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            if let line = queued.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { return .line(line) }
            guard isConnected else { return .closed }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { return .timedOut }
            var request = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&request, 1, Int32(min(remaining, 0.25) * 1000)) > 0 else { continue }
            let count = read(descriptor, &buffer, buffer.count)
            if count > 0 {
                let ready = lines.append(Data(buffer[0..<count]))
                queued.withLock { $0.append(contentsOf: ready) }
            } else if count == 0 || (errno != EINTR && errno != EAGAIN) {
                close()
            }
        }
    }
}
