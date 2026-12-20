import Foundation
import Synchronization
import Testing
import XCastKit
@testable import MediaKit

private final class FakeSpotifyBridge: SpotifyBridging, Sendable {
    struct State: Sendable {
        var running = true
        var snapshot: SpotifySnapshot?
        var calls: [String] = []
    }

    private let state: Mutex<State>

    init(snapshot: SpotifySnapshot? = nil, running: Bool = true) {
        self.state = Mutex(State(running: running, snapshot: snapshot))
    }

    var calls: [String] { state.withLock { $0.calls } }

    func setSnapshot(_ snapshot: SpotifySnapshot?) {
        state.withLock { $0.snapshot = snapshot }
    }

    func isSpotifyRunning() -> Bool {
        state.withLock { $0.running }
    }

    func fetchSnapshot() async -> SpotifySnapshot? {
        state.withLock { $0.running ? $0.snapshot : nil }
    }

    func playPause() async {
        state.withLock {
            $0.calls.append("playPause")
            if var snap = $0.snapshot {
                snap.state = snap.isPlaying ? .paused : .playing
                $0.snapshot = snap
            }
        }
    }

    func nextTrack() async {
        state.withLock { $0.calls.append("nextTrack") }
    }

    func previousTrack() async {
        state.withLock { $0.calls.append("previousTrack") }
    }

    func setPosition(_ seconds: Double) async {
        state.withLock {
            $0.calls.append("seek:\(Int(seconds))")
            $0.snapshot?.position = seconds
        }
    }

    func setVolume(_ volume: Int) async {
        state.withLock {
            $0.calls.append("volume:\(volume)")
            $0.snapshot?.volume = volume
        }
    }

    func setShuffling(_ enabled: Bool) async {
        state.withLock {
            $0.calls.append("shuffle:\(enabled)")
            $0.snapshot?.isShuffling = enabled
        }
    }

    func setRepeating(_ enabled: Bool) async {
        state.withLock {
            $0.calls.append("repeat:\(enabled)")
            $0.snapshot?.isRepeating = enabled
        }
    }

    func openSpotify() async {
        state.withLock { $0.calls.append("openSpotify") }
    }
}

@Suite struct SpotifySnapshotTests {
    @Test func parsesAppleScriptOutputAndConvertsDurationFromMilliseconds() {
        let sep = SpotifySnapshotParser.fieldSeparator
        let raw = [
            "playing",
            "Midnight City",
            "M83",
            "Hurry Up, We're Dreaming",
            "243000",
            "61.5",
            "https://i.scdn.co/image/abc123",
            "spotify:track:6GyFP1nfCDB8lbD2bG0Hq9",
            "72",
            "true",
            "false"
        ].joined(separator: sep)

        let captured = Date(timeIntervalSince1970: 1_000)
        let snapshot = SpotifySnapshotParser.parse(raw, capturedAt: captured)
        #expect(snapshot != nil)
        #expect(snapshot?.state == .playing)
        #expect(snapshot?.trackName == "Midnight City")
        #expect(snapshot?.artist == "M83")
        #expect(snapshot?.album == "Hurry Up, We're Dreaming")
        #expect(snapshot?.duration == 243)
        #expect(snapshot?.position == 61.5)
        #expect(snapshot?.artworkURL?.absoluteString == "https://i.scdn.co/image/abc123")
        #expect(snapshot?.webURL?.absoluteString == "https://open.spotify.com/track/6GyFP1nfCDB8lbD2bG0Hq9")
        #expect(snapshot?.volume == 72)
        #expect(snapshot?.isShuffling == true)
        #expect(snapshot?.isRepeating == false)
    }

    @Test func rejectsEmptyOrIncompleteOutput() {
        #expect(SpotifySnapshotParser.parse("") == nil)
        #expect(SpotifySnapshotParser.parse("playing\u{1F}only-two") == nil)
    }

    @Test func interpolatesProgressOnlyWhilePlaying() {
        let start = Date(timeIntervalSince1970: 500)
        let playing = SpotifySnapshot(
            state: .playing,
            trackName: "Song",
            artist: "Artist",
            album: "Album",
            duration: 200,
            position: 50,
            artworkURL: nil,
            trackURI: nil,
            volume: 60,
            isShuffling: false,
            isRepeating: false,
            capturedAt: start
        )
        #expect(playing.interpolatedPosition(at: start.addingTimeInterval(25)) == 75)
        #expect(playing.progress(at: start.addingTimeInterval(50)) == 0.5)
        #expect(playing.interpolatedPosition(at: start.addingTimeInterval(999)) == 200)

        var paused = playing
        paused.state = .paused
        #expect(paused.interpolatedPosition(at: start.addingTimeInterval(25)) == 50)
    }

    @Test func formatsMinutesAndHoursCleanly() {
        #expect(SpotifySnapshot.formatTime(0) == "0:00")
        #expect(SpotifySnapshot.formatTime(65) == "1:05")
        #expect(SpotifySnapshot.formatTime(3661) == "1:01:01")
    }
}

@MainActor
@Suite struct MediaModuleTests {
    private func sampleSnapshot(state: SpotifyPlaybackState = .playing) -> SpotifySnapshot {
        SpotifySnapshot(
            state: state,
            trackName: "Starlight",
            artist: "Muse",
            album: "Black Holes and Revelations",
            duration: 240,
            position: 30,
            artworkURL: nil,
            trackURI: "spotify:track:3skn2lauGk7Dx6bVIt5DVj",
            volume: 65,
            isShuffling: false,
            isRepeating: false
        )
    }

    @Test func nowPlayingHighlightIsAlwaysAvailableWithoutCommandClutter() async {
        let context = ModuleContext.sandboxed("media-highlights")
        let bridge = FakeSpotifyBridge(snapshot: nil)
        let module = MediaModule(context: context, bridge: bridge)

        #expect(module.commands().isEmpty)
        #expect(module.launcherHighlights().count == 1)
        #expect(module.launcherHighlights().first?.title == "Now Playing")

        bridge.setSnapshot(sampleSnapshot(state: .playing))
        await module.controller.refresh()

        let highlights = module.launcherHighlights()
        #expect(highlights.count == 1)
        #expect(highlights.first?.title == "Starlight")
        #expect(context.detachedHost?.menuBarStatuses["media"]?.text == "Starlight — Muse")

        module.controller.settingsStore.update { $0.showNowPlayingHighlight = false }
        #expect(module.launcherHighlights().isEmpty)

        module.controller.settingsStore.update { $0.showInMenuBar = false }
        #expect(context.detachedHost?.menuBarStatuses["media"] == nil)
    }

    @Test func stoppingPreventsPendingPlaybackFromRestoringTheMenu() async {
        let context = ModuleContext.sandboxed("media-stop")
        let bridge = FakeSpotifyBridge(snapshot: sampleSnapshot())
        let module = MediaModule(context: context, bridge: bridge)
        module.start()
        await module.controller.refresh()
        module.controller.nextTrack()
        module.stop()
        await Task.yield()
        #expect(module.controller.snapshot == nil)
        #expect(context.detachedHost?.menuBarStatuses["media"] == nil)
    }

    @Test func muteToggleRestoresPreviousVolume() async {
        let context = ModuleContext.sandboxed("media-mute")
        let bridge = FakeSpotifyBridge(snapshot: sampleSnapshot())
        let controller = SpotifyController(bridge: bridge, context: context)
        await controller.refresh()

        #expect(controller.toggleMute() == true)
        #expect(controller.snapshot?.volume == 0)

        #expect(controller.toggleMute() == false)
        #expect(controller.snapshot?.volume == 65)
    }

    @Test func searchQueryMatchesNowPlayingAndTrack() async {
        let context = ModuleContext.sandboxed("media-search")
        let bridge = FakeSpotifyBridge(snapshot: sampleSnapshot())
        let module = MediaModule(context: context, bridge: bridge)
        await module.controller.refresh()

        #expect(module.results(for: "spotify").count == 1)
        #expect(module.results(for: "starlight").count == 1)
        #expect(module.results(for: "unrelated").isEmpty)
    }

    @Test func openingPlayerOpensMediaWorkspaceInLauncher() async {
        let context = ModuleContext.sandboxed("media-player")
        let bridge = FakeSpotifyBridge(snapshot: sampleSnapshot())
        let module = MediaModule(context: context, bridge: bridge)
        await module.controller.refresh()

        module.openPlayer()
        #expect(context.detachedHost?.openedWorkspaces == ["media"])
        #expect(module.workspace()?.title == "Now Playing")
        #expect(module.livePills().count == 1)
        #expect(module.livePills().first?.title == "Starlight")
    }
}
