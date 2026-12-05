import Foundation

public enum SpotifyPlaybackState: String, Sendable, Equatable {
    case playing
    case paused
    case stopped
}

public struct SpotifySnapshot: Sendable, Equatable {
    public var state: SpotifyPlaybackState
    public var trackName: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var position: Double
    public var artworkURL: URL?
    public var trackURI: String?
    public var volume: Int
    public var isShuffling: Bool
    public var isRepeating: Bool
    public var capturedAt: Date

    public init(state: SpotifyPlaybackState, trackName: String, artist: String, album: String,
                duration: Double, position: Double, artworkURL: URL?, trackURI: String?,
                volume: Int, isShuffling: Bool, isRepeating: Bool, capturedAt: Date = Date()) {
        self.state = state
        self.trackName = trackName
        self.artist = artist
        self.album = album
        self.duration = max(0, duration)
        self.position = max(0, position)
        self.artworkURL = artworkURL
        self.trackURI = trackURI
        self.volume = min(max(volume, 0), 100)
        self.isShuffling = isShuffling
        self.isRepeating = isRepeating
        self.capturedAt = capturedAt
    }

    public var isPlaying: Bool { state == .playing }
    public var hasTrack: Bool { !trackName.isEmpty }

    public var subtitle: String {
        switch (artist.isEmpty, album.isEmpty) {
        case (false, false): "\(artist) · \(album)"
        case (false, true): artist
        case (true, false): album
        case (true, true): "Spotify"
        }
    }

    public func interpolatedPosition(at date: Date) -> Double {
        guard isPlaying else { return min(max(position, 0), max(duration, position)) }
        let next = position + max(0, date.timeIntervalSince(capturedAt))
        return duration > 0 ? min(next, duration) : next
    }

    public func progress(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(interpolatedPosition(at: date) / duration, 0), 1)
    }

    public var webURL: URL? {
        guard let trackURI else { return nil }
        let parts = trackURI.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return URL(string: trackURI) }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }

    public static func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

public enum SpotifySnapshotParser {
    public static let fieldSeparator = "\u{1F}"

    public static func parse(_ raw: String, capturedAt: Date = Date()) -> SpotifySnapshot? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fields = trimmed.components(separatedBy: fieldSeparator).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard fields.count >= 11, !fields[1].isEmpty else { return nil }
        let rawDuration = Double(fields[4]) ?? 0
        return SpotifySnapshot(
            state: SpotifyPlaybackState(rawValue: fields[0].lowercased()) ?? .stopped,
            trackName: fields[1],
            artist: fields[2],
            album: fields[3],
            duration: rawDuration > 1000 ? rawDuration / 1000.0 : rawDuration,
            position: Double(fields[5]) ?? 0,
            artworkURL: fields[6].isEmpty ? nil : URL(string: fields[6]),
            trackURI: fields[7].isEmpty ? nil : fields[7],
            volume: Int(Double(fields[8]) ?? 50),
            isShuffling: fields[9].lowercased() == "true",
            isRepeating: fields[10].lowercased() == "true",
            capturedAt: capturedAt
        )
    }
}
