import Foundation
import Synchronization

public final class LineAccumulator: Sendable {
    private let buffer = Mutex(Data())

    public init() {}

    public func append(_ data: Data) -> [String] {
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

    public func remainder() -> String {
        buffer.withLock { buffer in
            defer { buffer.removeAll() }
            return String(decoding: buffer, as: UTF8.self)
        }
    }
}
