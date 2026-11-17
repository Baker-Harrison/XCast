import Foundation
import os
import Synchronization

public struct JSONFileStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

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
        do {
            return try decoder.decode(type, from: data)
        } catch {
            quarantineCorruptFile(named: name, reason: error)
            return nil
        }
    }

    @discardableResult
    func quarantineCorruptFile(named name: String, reason: Error, date: Date = Date()) -> URL? {
        let stamp = Int(date.timeIntervalSince1970)
        let destination = url(for: "\(name).corrupt-\(stamp)")
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: url(for: name), to: destination)
            Self.log.error("Quarantined unreadable \(name, privacy: .public): \(reason.localizedDescription, privacy: .public)")
            return destination
        } catch {
            Self.log.error("Could not quarantine \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static let log = Logger(subsystem: "app.xcast", category: "storage")

    public func saveInBackground<T: Encodable & Sendable>(_ value: T, to name: String) {
        let store = self
        BackgroundWriter.shared.enqueue(url(for: name)) { store.save(value, to: name) }
    }

    public static func flushPendingWrites() {
        BackgroundWriter.shared.flush()
    }

    @discardableResult
    public func save<T: Encodable>(_ value: T, to name: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(value)
            try data.write(to: url(for: name), options: .atomic)
            return true
        } catch {
            Self.log.error("Failed to save \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}

private final class BackgroundWriter: Sendable {
    static let shared = BackgroundWriter()
    private let queue = DispatchQueue(label: "xcast.json-writes", qos: .utility)
    private let pending = Mutex<[URL: @Sendable () -> Void]>([:])
    private static let delay: TimeInterval = 0.3

    func enqueue(_ url: URL, _ write: @escaping @Sendable () -> Void) {
        let isFirst = pending.withLock { pending in
            let first = pending[url] == nil
            pending[url] = write
            return first
        }
        guard isFirst else { return }
        queue.asyncAfter(deadline: .now() + Self.delay) { [self] in
            pending.withLock { $0.removeValue(forKey: url) }?()
        }
    }

    func flush() {
        let all = pending.withLock { pending in
            let writes = Array(pending.values)
            pending.removeAll()
            return writes
        }
        queue.sync { all.forEach { $0() } }
    }
}
