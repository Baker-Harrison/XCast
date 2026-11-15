import Foundation

/// Minimal JSON persistence for Codable values.
public struct JSONFileStore {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/XCast` (created on demand).
    public static var applicationSupport: JSONFileStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return JSONFileStore(directory: base.appendingPathComponent("XCast", isDirectory: true))
    }

    public func url(for name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    public func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(for: name)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    /// Saves off the calling thread. Saves of the same file within a moment of each other collapse
    /// into one write of the latest value (editing a snippet writes once, not once per keystroke).
    /// `JSONFileStore.flushPendingWrites()` writes anything still queued.
    public func saveInBackground<T: Encodable>(_ value: T, to name: String) {
        let box = UncheckedBox(value)
        let store = self
        BackgroundWriter.shared.enqueue(url(for: name)) { store.save(box.value, to: name) }
    }

    /// Writes every queued background save now. Call before quitting.
    public static func flushPendingWrites() {
        BackgroundWriter.shared.flush()
    }

    @discardableResult
    public func save<T: Encodable>(_ value: T, to name: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(value)
            try data.write(to: url(for: name), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// Carries a value that is only read on the writer queue after the caller hands it over.
private struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// One serial queue for all JSON writes, coalescing by file.
private final class BackgroundWriter: @unchecked Sendable {
    static let shared = BackgroundWriter()
    private let queue = DispatchQueue(label: "xcast.json-writes", qos: .utility)
    private let lock = NSLock()
    private var pending: [URL: @Sendable () -> Void] = [:]
    private static let delay: TimeInterval = 0.3

    func enqueue(_ url: URL, _ write: @escaping @Sendable () -> Void) {
        let isFirst = lock.withLock { () -> Bool in
            let first = pending[url] == nil
            pending[url] = write
            return first
        }
        guard isFirst else { return }
        queue.asyncAfter(deadline: .now() + Self.delay) { [self] in
            let w = lock.withLock { pending.removeValue(forKey: url) }
            w?()
        }
    }

    func flush() {
        let all = lock.withLock { () -> [@Sendable () -> Void] in
            let writes = Array(pending.values)
            pending.removeAll()
            return writes
        }
        queue.sync { all.forEach { $0() } }
    }
}
