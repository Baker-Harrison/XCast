import CoreGraphics
import Foundation

@MainActor
final class TitleReadCoalescer {
    private var pending = Set<CGWindowID>()
    private let delay: Duration

    init(delay: Duration = .milliseconds(300)) {
        self.delay = delay
    }

    func schedule(_ windowID: CGWindowID, read: @escaping @MainActor () -> Void) {
        guard pending.insert(windowID).inserted else { return }
        Task { [weak self] in
            try? await Task.sleep(for: self?.delay ?? .zero)
            self?.pending.remove(windowID)
            read()
        }
    }
}
