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

    func url(for fileName: String) -> URL { directory.appendingPathComponent(fileName) }

    func store(imageData: Data) -> StoredClipboardImage? {
        guard imageData.count <= Self.maxSourceBytes,
              let rep = NSBitmapImageRep(data: imageData),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let fileName = "\(SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined().prefix(32)).png"
        let target = url(for: fileName)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
            } else {
                try png.write(to: target, options: .atomic)
            }
        } catch { return nil }
        return StoredClipboardImage(fileName: fileName, summary: "Image \(rep.pixelsWide)×\(rep.pixelsHigh)")
    }

    func image(named fileName: String) -> NSImage? { NSImage(contentsOf: url(for: fileName)) }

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
