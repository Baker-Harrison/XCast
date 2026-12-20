import Foundation
import os
import Synchronization

private let storageLog = Logger(subsystem: "app.xcast", category: "storage")

public enum CorruptFileQuarantine {
    @discardableResult
    public static func quarantine(_ url: URL, reason: Error, date: Date = Date()) -> URL? {
        let dest = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).corrupt-\(Int(date.timeIntervalSince1970))")
        do {
            try? FileManager.default.removeItem(at: dest); try FileManager.default.moveItem(at: url, to: dest)
            storageLog.error("Quarantined unreadable \(url.lastPathComponent, privacy: .public): \(reason.localizedDescription, privacy: .public)")
            return dest
        } catch {
            storageLog.error("Could not quarantine \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

public struct JSONFileStore: Sendable {
    public let directory: URL
    private let writer = BackgroundWriter()
    public init(directory: URL) { self.directory = directory }
    public func url(for name: String) -> URL { directory.appendingPathComponent(name) }
    public func flushPendingWrites() { writer.flush() }
    public func saveInBackground<T: Encodable & Sendable>(_ value: T, to name: String) { writer.enqueue(url(for: name)) { self.save(value, to: name) } }

    public static var applicationSupportDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")).appendingPathComponent("XCast", isDirectory: true)
    }

    public func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(for: name)) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        do { return try dec.decode(type, from: data) }
        catch { CorruptFileQuarantine.quarantine(url(for: name), reason: error); return nil }
    }

    @discardableResult
    public func save<T: Encodable>(_ value: T, to name: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys]
            try enc.encode(value).write(to: url(for: name), options: .atomic); return true
        } catch {
            storageLog.error("Failed to save \(name, privacy: .public): \(error.localizedDescription, privacy: .public)"); return false
        }
    }
}

private final class BackgroundWriter: Sendable {
    private let queue = DispatchQueue(label: "xcast.json-writes", qos: .utility)
    private let pending = Mutex<[URL: @Sendable () -> Void]>([:])

    func enqueue(_ url: URL, _ write: @escaping @Sendable () -> Void) {
        guard pending.withLock({ let first = $0[url] == nil; $0[url] = write; return first }) else { return }
        queue.asyncAfter(deadline: .now() + 0.3) { [self] in pending.withLock { $0.removeValue(forKey: url) }?() }
    }

    func flush() {
        let all = pending.withLock { let w = Array($0.values); $0.removeAll(); return w }
        queue.sync { all.forEach { $0() } }
    }
}
