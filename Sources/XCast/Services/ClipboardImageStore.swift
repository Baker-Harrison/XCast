import AppKit
import CryptoKit
import XCastCore

struct StoredClipboardImage: Sendable, Equatable {
    let fileName: String
    let summary: String
}

struct ClipboardImageStore: Sendable {
    static let maxSourceBytes = 25_000_000
    static let pruneGracePeriod: TimeInterval = 60

    let directory: URL

    static var standard: ClipboardImageStore {
        ClipboardImageStore(directory: JSONFileStore.applicationSupportDirectory.appendingPathComponent("clipboard-images", isDirectory: true))
    }

    func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    func store(imageData: Data) -> StoredClipboardImage? {
        guard imageData.count <= Self.maxSourceBytes,
              let representation = NSBitmapImageRep(data: imageData),
              let png = representation.representation(using: .png, properties: [:]) else { return nil }
        let digest = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined().prefix(32)
        let fileName = "\(digest).png"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url(for: fileName).path) {
                try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url(for: fileName).path)
            } else {
                try png.write(to: url(for: fileName), options: .atomic)
            }
        } catch {
            return nil
        }
        return StoredClipboardImage(fileName: fileName,
                                    summary: "Image \(representation.pixelsWide)×\(representation.pixelsHigh)")
    }

    func image(named fileName: String) -> NSImage? {
        NSImage(contentsOf: url(for: fileName))
    }

    func prune(keeping referenced: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let cutoff = Date().addingTimeInterval(-Self.pruneGracePeriod)
        for name in names where !referenced.contains(name) {
            let modified = (try? url(for: name).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            guard let modified, modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: url(for: name))
        }
    }
}
