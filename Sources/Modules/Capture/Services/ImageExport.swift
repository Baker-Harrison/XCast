import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageExport {
    static func data(_ img: CGImage, format: ImageFormat, quality: Double = 0.9) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        var image = img
        if format == .jpg || format == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = quality
            if format == .jpg { image = img.flattened() }
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func write(_ img: CGImage, to url: URL, format: ImageFormat, quality: Double = 0.9) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, format.utType.identifier as CFString, 1, nil) else {
            throw CaptureError.failed("Could not encode image")
        }
        var props: [CFString: Any] = [:]
        var image = img
        if format == .jpg || format == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = quality
            if format == .jpg { image = img.flattened() }
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tmp)
            throw CaptureError.failed("Could not encode image")
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    }

    static func load(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

enum FileNamer {
    static func name(prefix: String = "XCast", suffix: String = "") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(prefix) \(f.string(from: Date()))\(suffix)"
    }

    static func unique(dir: URL, base: String, ext: String) -> URL {
        var url = dir.appendingPathComponent(base).appendingPathExtension(ext)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(i))").appendingPathExtension(ext)
            i += 1
        }
        return url
    }
}
