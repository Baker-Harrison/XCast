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

    public init(
        state: SpotifyPlaybackState,
        trackName: String,
        artist: String,
        album: String,
        duration: Double,
        position: Double,
        artworkURL: URL?,
        trackURI: String?,
        volume: Int,
        isShuffling: Bool,
        isRepeating: Bool,
        capturedAt: Date = Date()
    ) {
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
        case (false, false): return "\(artist) · \(album)"
        case (false, true): return artist
        case (true, false): return album
        case (true, true): return "Spotify"
        }
    }

    public func interpolatedPosition(at date: Date) -> Double {
        guard isPlaying else { return min(max(position, 0), max(duration, position)) }
        let elapsed = max(0, date.timeIntervalSince(capturedAt))
        let next = position + elapsed
        return duration > 0 ? min(next, duration) : next
    }

    public func progress(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(interpolatedPosition(at: date) / duration, 0), 1)
    }

    public var webURL: URL? {
        guard let trackURI else { return nil }
        let parts = trackURI.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else {
            return URL(string: trackURI)
        }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }

    public static func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

public enum SpotifySnapshotParser {
    public static let fieldSeparator = "\u{1F}"

    public static func parse(_ raw: String, capturedAt: Date = Date()) -> SpotifySnapshot? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fields = trimmed.components(separatedBy: fieldSeparator)
        guard fields.count >= 11 else { return nil }

        let stateText = fields[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let state = SpotifyPlaybackState(rawValue: stateText) ?? .stopped
        let trackName = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trackName.isEmpty else { return nil }

        let artist = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDuration = Double(fields[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let durationSeconds = rawDuration > 1000 ? rawDuration / 1000.0 : rawDuration
        let position = Double(fields[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let artworkString = fields[6].trimmingCharacters(in: .whitespacesAndNewlines)
        let artworkURL = artworkString.isEmpty ? nil : URL(string: artworkString)
        let uriString = fields[7].trimmingCharacters(in: .whitespacesAndNewlines)
        let trackURI = uriString.isEmpty ? nil : uriString
        let volume = Int(Double(fields[8].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 50)
        let shuffling = fields[9].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
        let repeating = fields[10].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"

        return SpotifySnapshot(
            state: state,
            trackName: trackName,
            artist: artist,
            album: album,
            duration: durationSeconds,
            position: position,
            artworkURL: artworkURL,
            trackURI: trackURI,
            volume: volume,
            isShuffling: shuffling,
            isRepeating: repeating,
            capturedAt: capturedAt
        )
    }
}
