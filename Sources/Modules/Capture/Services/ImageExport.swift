import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageExport {
    static func data(_ img: CGImage, format: ImageFormat, quality: Double = 0.9) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil),
              encode(img, to: dest, format: format, quality: quality) else { return nil }
        return data as Data
    }
    static func write(_ img: CGImage, to url: URL, format: ImageFormat, quality: Double = 0.9) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, format.utType.identifier as CFString, 1, nil),
              encode(img, to: dest, format: format, quality: quality) else {
            try? FileManager.default.removeItem(at: tmp); throw CaptureError.failed("Could not encode image")
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    }
    private static func encode(_ img: CGImage, to dest: CGImageDestination, format: ImageFormat, quality: Double) -> Bool {
        let props: [CFString: Any] = (format == .jpg || format == .heic) ? [kCGImageDestinationLossyCompressionQuality: quality] : [:]
        CGImageDestinationAddImage(dest, format == .jpg ? img.flattened() : img, props as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }
    static func load(_ url: URL) -> CGImage? { CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
    static func thumbnail(_ url: URL, maxPixels: Int, cacheImmediately: Bool = false) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels, kCGImageSourceCreateThumbnailWithTransform: true]
        if cacheImmediately { opts[kCGImageSourceShouldCacheImmediately] = true }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

enum FileNamer {
    static func name(prefix: String = "XCast", suffix: String = "") -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"; return "\(prefix) \(f.string(from: Date()))\(suffix)"
    }
    static func unique(dir: URL, base: String, ext: String) -> URL {
        var url = dir.appendingPathComponent(base).appendingPathExtension(ext), i = 2
        while FileManager.default.fileExists(atPath: url.path) { url = dir.appendingPathComponent("\(base) (\(i))").appendingPathExtension(ext); i += 1 }
        return url
    }
}

enum OCR {
    static func recognize(_ img: CGImage, keepLineBreaks: Bool = true, detectQR: Bool = true) async -> String {
        await Task.detached(priority: .userInitiated) {
            let source = img.width < 800 ? (img.resized(to: CGSize(width: img.width * 2, height: img.height * 2)) ?? img) : img
            let text = VNRecognizeTextRequest(), codes = VNDetectBarcodesRequest()
            text.recognitionLevel = .accurate; text.usesLanguageCorrection = true; text.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: source, options: [:]).perform(detectQR ? [text, codes] : [text])
            var lines: [[VNRecognizedTextObservation]] = []
            for o in (text.results ?? []).sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
                if let f = lines.last?.first, abs(f.boundingBox.midY - o.boundingBox.midY) < min(f.boundingBox.height, o.boundingBox.height) * 0.5 {
                    lines[lines.count - 1].append(o)
                } else { lines.append([o]) }
            }
            var result = lines.map { $0.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") }
                .joined(separator: keepLineBreaks ? "\n" : " ")
            let payloads = (codes.results ?? []).compactMap(\.payloadStringValue)
            if !payloads.isEmpty { result = payloads.joined(separator: "\n") + (result.isEmpty ? "" : "\n\n" + result) }
            return result.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
}
