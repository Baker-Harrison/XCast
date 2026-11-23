import AppKit
import Foundation

public protocol SpotifyBridging: Sendable {
    func isSpotifyRunning() -> Bool
    func fetchSnapshot() async -> SpotifySnapshot?
    func playPause() async
    func nextTrack() async
    func previousTrack() async
    func setPosition(_ seconds: Double) async
    func setVolume(_ volume: Int) async
    func setShuffling(_ enabled: Bool) async
    func setRepeating(_ enabled: Bool) async
    func openSpotify() async
}

public struct AppleScriptSpotifyBridge: SpotifyBridging {
    public static let bundleIdentifier = "com.spotify.client"

    public init() {}

    public func isSpotifyRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).isEmpty
    }

    public func fetchSnapshot() async -> SpotifySnapshot? {
        guard isSpotifyRunning() else { return nil }
        let script = """
        tell application id "com.spotify.client"
            set sep to ASCII character 31
            set pState to (player state as string)
            if pState is "stopped" then return ""
            set tName to (name of current track)
            set tArtist to (artist of current track)
            set tAlbum to (album of current track)
            set tDur to (duration of current track)
            set tPos to (player position)
            set tArt to (artwork url of current track)
            set tURL to (spotify url of current track)
            set tVol to (sound volume)
            set tShuf to (shuffling)
            set tRep to (repeating)
            return pState & sep & tName & sep & tArtist & sep & tAlbum & sep & (tDur as string) & sep & (tPos as string) & sep & tArt & sep & tURL & sep & (tVol as string) & sep & (tShuf as string) & sep & (tRep as string)
        end tell
        """
        guard let output = await runAppleScript(script) else { return nil }
        return SpotifySnapshotParser.parse(output)
    }

    public func playPause() async {
        guard isSpotifyRunning() else {
            await openSpotify()
            return
        }
        _ = await runAppleScript("tell application id \"com.spotify.client\" to playpause")
    }

    public func nextTrack() async {
        guard isSpotifyRunning() else { return }
        _ = await runAppleScript("tell application id \"com.spotify.client\" to next track")
    }

    public func previousTrack() async {
        guard isSpotifyRunning() else { return }
        _ = await runAppleScript("tell application id \"com.spotify.client\" to previous track")
    }

    public func setPosition(_ seconds: Double) async {
        guard isSpotifyRunning() else { return }
        let clamped = max(0, seconds)
        _ = await runAppleScript("tell application id \"com.spotify.client\" to set player position to \(clamped)")
    }

    public func setVolume(_ volume: Int) async {
        guard isSpotifyRunning() else { return }
        let clamped = min(max(volume, 0), 100)
        _ = await runAppleScript("tell application id \"com.spotify.client\" to set sound volume to \(clamped)")
    }

    public func setShuffling(_ enabled: Bool) async {
        guard isSpotifyRunning() else { return }
        _ = await runAppleScript("tell application id \"com.spotify.client\" to set shuffling to \(enabled ? "true" : "false")")
    }

    public func setRepeating(_ enabled: Bool) async {
        guard isSpotifyRunning() else { return }
        _ = await runAppleScript("tell application id \"com.spotify.client\" to set repeating to \(enabled ? "true" : "false")")
    }

    public func openSpotify() async {
        await MainActor.run {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    private func runAppleScript(_ source: String) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            do {
                try process.run()
            } catch {
                return nil
            }
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        }.value
    }
}
