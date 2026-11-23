import AppKit
import Foundation

@MainActor
public final class ArtworkCache: ObservableObject {
    @Published public private(set) var currentImage: NSImage?
    @Published public private(set) var currentURL: URL?

    private var images: [URL: NSImage] = [:]
    private var order: [URL] = []
    private var activeTask: Task<Void, Never>?
    private let limit = 24

    public init() {}

    public func load(_ url: URL?) {
        if url == currentURL {
            if let url, let cached = images[url], currentImage !== cached {
                currentImage = cached
            }
            return
        }
        activeTask?.cancel()
        activeTask = nil
        currentURL = url

        guard let url else {
            currentImage = nil
            return
        }
        if let cached = images[url] {
            currentImage = cached
            return
        }
        currentImage = nil
        activeTask = Task { [weak self] in
            guard let data = try? await URLSession.shared.data(from: url).0,
                  !Task.isCancelled,
                  let image = NSImage(data: data) else { return }
            self?.store(image, for: url)
        }
    }

    private func store(_ image: NSImage, for url: URL) {
        images[url] = image
        order.removeAll { $0 == url }
        order.append(url)
        while order.count > limit {
            let oldest = order.removeFirst()
            images.removeValue(forKey: oldest)
        }
        if currentURL == url {
            currentImage = image
        }
    }

    public func releaseMemory() {
        activeTask?.cancel()
        activeTask = nil
        if let currentURL, let current = images[currentURL] {
            images = [currentURL: current]
            order = [currentURL]
        } else {
            images.removeAll()
            order.removeAll()
        }
    }
}
