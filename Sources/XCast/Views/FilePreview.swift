import AppKit
import QuickLookThumbnailing
import SwiftUI

@MainActor
enum FilePreviewCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 48
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    static func purge() { cache.removeAllObjects() }

    private static func key(_ path: String, _ pixels: Int) -> NSString {
        "\(pixels):\(path)" as NSString
    }

    static func cached(_ path: String, pixels: Int) -> NSImage? {
        cache.object(forKey: key(path, pixels))
    }

    static func load(_ path: String, pixels: Int, scale: CGFloat) async -> NSImage? {
        if let hit = cached(path, pixels: pixels) { return hit }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: pixels, height: pixels),
                                                   scale: scale, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        let cg = rep.cgImage
        let image = NSImage(cgImage: cg, size: CGSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
        cache.setObject(image, forKey: key(path, pixels), cost: cg.bytesPerRow * cg.height)
        return image
    }
}

struct FilePreviewView: View {
    let path: String
    var size: CGFloat
    var cornerRadius: CGFloat = 4
    @State private var loadedImage: NSImage?
    @Environment(\.displayScale) private var displayScale

    private var image: NSImage? {
        FilePreviewCache.cached(path, pixels: Int(size)) ?? loadedImage
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: path) {
            let pixels = Int(size)
            if FilePreviewCache.cached(path, pixels: pixels) != nil { return }
            loadedImage = nil
            loadedImage = await FilePreviewCache.load(path, pixels: pixels, scale: displayScale)
        }
    }
}
