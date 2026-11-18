import AppKit
import Foundation

enum AttachmentIO {
    static let directMediaTypes = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp"]
    static let directLimit = 3_500_000
    static let longestSide: CGFloat = 1800

    static func encode(_ attachment: AgentAttachment) -> EncodedImage? {
        guard attachment.kind == .image, let data = FileManager.default.contents(atPath: attachment.path) else { return nil }
        let ext = URL(fileURLWithPath: attachment.path).pathExtension.lowercased()
        if let mediaType = directMediaTypes[ext], data.count <= directLimit {
            return EncodedImage(mediaType: mediaType, base64: data.base64EncodedString())
        }
        guard let image = NSImage(data: data), let jpeg = jpegData(image) else { return nil }
        return EncodedImage(mediaType: "image/jpeg", base64: jpeg.base64EncodedString())
    }

    static func jpegData(_ image: NSImage) -> Data? {
        let size = image.size
        let scale = min(1, longestSide / max(size.width, size.height, 1))
        let target = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(target.width), pixelsHigh: Int(target.height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: target).fill()
        image.draw(in: NSRect(origin: .zero, size: target))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    static func save(_ image: NSImage, in directory: URL) -> AgentAttachment? {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return save(png, extension: "png", in: directory)
    }

    static func save(_ data: Data, extension ext: String, in directory: URL) -> AgentAttachment? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Pasted \(Self.stamp()).\(ext)")
        guard (try? data.write(to: url)) != nil else { return nil }
        return AgentAttachment(kind: .image, path: url.path)
    }

    static func saveText(_ text: String, in directory: URL) -> AgentAttachment? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Pasted \(Self.stamp()).txt")
        guard (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return AgentAttachment(kind: .file, path: url.path)
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss.SSS"
        return formatter.string(from: Date())
    }

    @MainActor
    static func attachments(from pasteboard: NSPasteboard, savingInto directory: URL) -> [AgentAttachment] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls.map { AgentAttachment.forFile($0.path) }
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let image = NSImage(data: data) {
                return save(image, in: directory).map { [$0] } ?? []
            }
        }
        return []
    }
}

enum ProjectFiles {
    static func list(in folder: String, limit: Int = 20_000) async -> [String] {
        if let tracked = await git(folder), !tracked.isEmpty { return Array(tracked.prefix(limit)) }
        return await Task.detached(priority: .utility) { walk(folder, limit: limit) }.value
    }

    private static func git(_ folder: String) async -> [String]? {
        guard FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent(".git")) else { return nil }
        let output = await ClaudeCLI.run("/usr/bin/git", ["-C", folder, "ls-files", "--cached", "--others", "--exclude-standard"], timeout: 10)
        guard output.status == 0 else { return nil }
        return output.text.split(separator: "\n").map(String.init)
    }

    private static func walk(_ folder: String, limit: Int) -> [String] {
        let root = URL(fileURLWithPath: folder)
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [String] = []
        for case let url as URL in walker {
            if FileMentions.skippedDirectories.contains(url.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { continue }
            found.append(String(url.path.dropFirst(root.path.count + 1)))
            if found.count >= limit { break }
        }
        return found
    }
}
