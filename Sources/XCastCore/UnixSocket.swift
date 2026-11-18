import Darwin
import Foundation

public enum UnixSocketError: Error, LocalizedError, Equatable {
    case pathTooLong(String)
    case alreadyServed(String)
    case system(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .pathTooLong(let path): "Socket path is too long: \(path)"
        case .alreadyServed(let path): "Another process already serves \(path)"
        case .system(let action, let code): "\(action) failed: \(String(cString: strerror(code)))"
        }
    }
}

public enum UnixSocket {
    public static func connect(to path: String) -> SocketConnection? {
        guard var address = try? makeAddress(path) else { return nil }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(descriptor)
            return nil
        }
        return SocketConnection(descriptor: descriptor)
    }

    public static func listen(at path: String) throws -> Int32 {
        var address = try makeAddress(path)
        if let existing = connect(to: path) {
            existing.close()
            throw UnixSocketError.alreadyServed(path)
        }
        unlink(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw UnixSocketError.system("socket", errno) }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw UnixSocketError.system("bind", code)
        }
        chmod(path, 0o600)
        guard Darwin.listen(descriptor, 8) == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw UnixSocketError.system("listen", code)
        }
        return descriptor
    }

    public static func accept(_ listener: Int32, timeout: TimeInterval) -> SocketConnection? {
        var request = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        guard poll(&request, 1, Int32(timeout * 1000)) > 0 else { return nil }
        let descriptor = Darwin.accept(listener, nil, nil)
        return descriptor >= 0 ? SocketConnection(descriptor: descriptor) : nil
    }

    private static func makeAddress(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { throw UnixSocketError.pathTooLong(path) }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strlcpy($0, path, capacity) }
        }
        return address
    }
}
