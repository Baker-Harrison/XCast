import Foundation

public struct MediaSettings: Codable, Equatable, Sendable {
    public var showNowPlayingHighlight: Bool
    public var showInMenuBar: Bool

    public init(showNowPlayingHighlight: Bool = true, showInMenuBar: Bool = true) {
        self.showNowPlayingHighlight = showNowPlayingHighlight
        self.showInMenuBar = showInMenuBar
    }

    public static let defaults = MediaSettings()
}
