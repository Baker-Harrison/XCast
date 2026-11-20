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
    private static let readBufferSize = 16384

    private let descriptor: Int32
    private let wakeRead: Int32
    private let wakeWrite: Int32
    private let isOpen = Mutex(true)
    private let lines = LineAccumulator()
    private let queued = Mutex<[String]>([])

    public init(descriptor: Int32) {
        self.descriptor = descriptor
        var pipes: [Int32] = [-1, -1]
        if pipe(&pipes) == 0 {
            wakeRead = pipes[0]
            wakeWrite = pipes[1]
        } else {
            wakeRead = -1
            wakeWrite = -1
        }
        var enabled: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: Self.sendTimeoutSeconds, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    deinit {
        close()
        if wakeRead >= 0 { Darwin.close(wakeRead) }
    }

    public var isConnected: Bool { isOpen.withLock { $0 } }

    @discardableResult
    public func send(_ data: Data) -> Bool {
        isOpen.withLock { open in
            guard open else { return false }
            guard FileDescriptorIO.writeAll(descriptor, data) else {
                closeLocked(&open)
                return false
            }
            return true
        }
    }

    public func close() {
        isOpen.withLock { open in
            closeLocked(&open)
        }
    }

    private func closeLocked(_ open: inout Bool) {
        guard open else { return }
        open = false
        Darwin.shutdown(descriptor, SHUT_RDWR)
        Darwin.close(descriptor)
        if wakeWrite >= 0 {
            var byte: UInt8 = 1
            _ = Darwin.write(wakeWrite, &byte, 1)
            Darwin.close(wakeWrite)
        }
    }

    public func readLine(timeout: TimeInterval? = nil) -> Read {
        let deadline = timeout.map { Date().addingTimeInterval($0) }
        while true {
            if let line = queued.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { return .line(line) }
            guard isConnected else { return .closed }
            let waitMs: Int32
            if let deadline {
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 { return .timedOut }
                waitMs = max(1, Int32(min(remaining * 1000, 3_600_000)))
            } else {
                waitMs = -1
            }
            var requests = [
                pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0),
                pollfd(fd: wakeRead, events: Int16(POLLIN), revents: 0),
            ]
            let fdCount: nfds_t = wakeRead >= 0 ? 2 : 1
            let ready = poll(&requests, fdCount, waitMs)
            if ready == 0 { continue }
            if ready < 0 {
                if errno == EINTR { continue }
                close()
                return .closed
            }
            if wakeRead >= 0 && requests[1].revents != 0 { return .closed }
            let count = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: Self.readBufferSize) { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                let readCount = read(descriptor, base, buffer.count)
                if readCount > 0 {
                    let readyLines = lines.append(Data(bytes: base, count: readCount))
                    queued.withLock { $0.append(contentsOf: readyLines) }
                }
                return readCount
            }
            if count == 0 || (count < 0 && errno != EINTR && errno != EAGAIN) {
                close()
            }
        }
    }
}
