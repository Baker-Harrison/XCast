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
            return pState & sep & (name of current track) & sep & (artist of current track) & sep & (album of current track) & sep & ((duration of current track) as string) & sep & ((player position) as string) & sep & (artwork url of current track) & sep & (spotify url of current track) & sep & ((sound volume) as string) & sep & ((shuffling) as string) & sep & ((repeating) as string)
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
        await tell("playpause")
    }

    public func nextTrack() async { await tell("next track") }
    public func previousTrack() async { await tell("previous track") }
    public func setPosition(_ seconds: Double) async { await tell("set player position to \(max(0, seconds))") }
    public func setVolume(_ volume: Int) async { await tell("set sound volume to \(min(max(volume, 0), 100))") }
    public func setShuffling(_ enabled: Bool) async { await tell("set shuffling to \(enabled ? "true" : "false")") }
    public func setRepeating(_ enabled: Bool) async { await tell("set repeating to \(enabled ? "true" : "false")") }

    public func openSpotify() async {
        await MainActor.run {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    private func tell(_ command: String) async {
        guard isSpotifyRunning() else { return }
        _ = await runAppleScript("tell application id \"\(Self.bundleIdentifier)\" to \(command)")
    }

    private func runAppleScript(_ source: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]
                let stdout = Pipe()
                process.standardOutput = stdout
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let data = stdout.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: String(data: data, encoding: .utf8))
            }
        }
    }
}
