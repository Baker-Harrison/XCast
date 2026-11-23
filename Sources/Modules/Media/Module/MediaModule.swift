import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class MediaModule: XCastModule {
    public let id = "media"
    public let name = "Media"
    public let summary = "Control Spotify playback with album art, live progress, an in-launcher player, and a floating mini player."
    public let symbol = "music.note"
    public let color = spotifyGreen

    let context: ModuleContext
    public let controller: SpotifyController
    private var playerSession: SpotifyPlayerSession?
    private lazy var miniPlayer = SpotifyMiniPlayer(controller: controller) { [weak self] in
        self?.openPlayer()
    }

    public convenience init(context: ModuleContext) {
        self.init(context: context, bridge: AppleScriptSpotifyBridge())
    }

    public init(context: ModuleContext, bridge: SpotifyBridging) {
        self.context = context
        self.controller = SpotifyController(bridge: bridge, context: context, moduleID: "media")
    }

    public func start() {
        controller.start()
    }

    public func stop() {
        closePlayer()
        miniPlayer.hide()
        controller.stop()
    }

    public func releaseMemory() {
        controller.releaseMemory()
    }

    public func launcherHighlights() -> [ModuleCommand] {
        guard controller.settings.showNowPlayingHighlight,
              let snapshot = controller.snapshot,
              snapshot.hasTrack else { return [] }
        return [nowPlayingCommand(for: snapshot)]
    }

    private static let baseKeywords = ["spotify", "music", "media", "song", "track", "audio", "now playing"]

    public func commands() -> [ModuleCommand] {
        let playing = controller.snapshot?.isPlaying == true
        let trackSubtitle = controller.snapshot.map { "\($0.trackName) — \($0.artist)" }

        var list: [ModuleCommand] = [
            ModuleCommand(
                id: "player",
                title: "Spotify Player",
                subtitle: trackSubtitle ?? "Open the in-launcher Spotify player",
                icon: .symbol("music.note.tv.fill", color),
                keywords: Self.baseKeywords + ["player", "album", "art", "controls"],
                action: .runInLauncher { [weak self] in
                    self?.openPlayer()
                    return nil
                }
            )
            .actionTitle("Open Player"),

            ModuleCommand(
                id: "play-pause",
                title: playing ? "Pause Spotify" : "Play Spotify",
                subtitle: trackSubtitle,
                icon: .symbol(playing ? "pause.fill" : "play.fill", color),
                keywords: Self.baseKeywords + ["play", "pause", "resume", "toggle"],
                action: .run { [weak self] in
                    guard let self else { return nil }
                    let wasPlaying = self.controller.snapshot?.isPlaying == true
                    self.controller.playPause()
                    return wasPlaying ? "Paused Spotify" : "Playing Spotify"
                }
            ),

            ModuleCommand(
                id: "next",
                title: "Next Track",
                subtitle: "Skip to the next Spotify track",
                icon: .symbol("forward.fill", color),
                keywords: Self.baseKeywords + ["next", "skip", "forward"],
                action: .run { [weak self] in
                    self?.controller.nextTrack()
                    return "Next track"
                }
            ),

            ModuleCommand(
                id: "previous",
                title: "Previous Track",
                subtitle: "Go back to the previous Spotify track",
                icon: .symbol("backward.fill", color),
                keywords: Self.baseKeywords + ["previous", "prev", "back", "rewind"],
                action: .run { [weak self] in
                    self?.controller.previousTrack()
                    return "Previous track"
                }
            ),

            ModuleCommand(
                id: "mini-player",
                title: miniPlayer.isVisible ? "Hide Spotify Mini Player" : "Show Spotify Mini Player",
                subtitle: "Floating always-on-top album art and controls",
                icon: .symbol("pip.enter", color),
                keywords: Self.baseKeywords + ["mini", "floating", "pip", "widget", "overlay"],
                action: .run { [weak self] in
                    guard let self else { return nil }
                    self.miniPlayer.toggle()
                    return self.miniPlayer.isVisible ? "Mini player shown" : "Mini player hidden"
                }
            ),

            ModuleCommand(
                id: "shuffle",
                title: controller.snapshot?.isShuffling == true ? "Turn Off Spotify Shuffle" : "Turn On Spotify Shuffle",
                icon: .symbol("shuffle", color),
                keywords: Self.baseKeywords + ["shuffle", "random"],
                action: .run { [weak self] in
                    guard let self else { return nil }
                    return self.controller.toggleShuffle() ? "Shuffle on" : "Shuffle off"
                }
            ),

            ModuleCommand(
                id: "repeat",
                title: controller.snapshot?.isRepeating == true ? "Turn Off Spotify Repeat" : "Turn On Spotify Repeat",
                icon: .symbol("repeat", color),
                keywords: Self.baseKeywords + ["repeat", "loop"],
                action: .run { [weak self] in
                    guard let self else { return nil }
                    return self.controller.toggleRepeat() ? "Repeat on" : "Repeat off"
                }
            ),

            ModuleCommand(
                id: "settings",
                title: "Media Settings",
                icon: .symbol("gearshape.fill", color),
                keywords: Self.baseKeywords + ["settings", "preferences"],
                action: .run { [weak self] in
                    guard let self else { return nil }
                    self.context.host.openSettings(self.id)
                    return nil
                }
            )
        ]

        if let snapshot = controller.snapshot, snapshot.hasTrack {
            list.insert(nowPlayingCommand(for: snapshot), at: 0)
        }
        return list
    }

    public func results(for query: String) -> [ModuleCommand] {
        if let volume = Self.parseVolumeQuery(query) {
            return [
                ModuleCommand(
                    id: "set-volume-\(volume)",
                    title: "Set Spotify Volume to \(volume)%",
                    subtitle: controller.snapshot?.trackName,
                    icon: .symbol(volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", color),
                    action: .run { [weak self] in
                        self?.controller.setVolume(volume)
                        return "Spotify volume \(volume)%"
                    }
                )
            ]
        }
        return []
    }

    public func menuItems() -> [NSMenuItem] {
        let title: String
        if let snapshot = controller.snapshot, snapshot.hasTrack {
            let prefix = snapshot.isPlaying ? "Pause" : "Play"
            title = "\(prefix): \(SpotifyController.menuBarLabel(for: snapshot))"
        } else {
            title = "Open Spotify Player"
        }
        let item = NSMenuItem(title: title, action: #selector(MenuTarget.trigger), keyEquivalent: "")
        let target = MenuTarget { [weak self] in
            guard let self else { return }
            if self.controller.snapshot?.hasTrack == true {
                self.controller.playPause()
            } else {
                self.openPlayer()
            }
        }
        item.target = target
        item.representedObject = target
        return [item]
    }

    public func settingsView() -> AnyView? {
        AnyView(MediaSettingsView(controller: controller))
    }

    public func openPlayer() {
        miniPlayer.hide()
        if let existing = playerSession, !existing.hosted.isClosed {
            context.host.presentEditor(existing.hosted)
            return
        }
        let session = SpotifyPlayerSession(
            controller: controller,
            host: context.host,
            openMiniPlayer: { [weak self] in
                self?.miniPlayer.show()
            },
            onClose: { [weak self] in
                self?.playerSession = nil
            }
        )
        playerSession = session
        context.host.presentEditor(session.hosted)
    }

    private func closePlayer() {
        guard let session = playerSession else { return }
        playerSession = nil
        context.host.dismissEditor(session.hosted)
    }

    private func nowPlayingCommand(for snapshot: SpotifySnapshot) -> ModuleCommand {
        let controller = self.controller
        let extras: [ModuleAction] = [
            ModuleAction(
                snapshot.isPlaying ? "Pause" : "Play",
                symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                keepsLauncherOpen: true,
                shortcut: .command("p")
            ) { [weak self] in
                guard let self else { return nil }
                let wasPlaying = self.controller.snapshot?.isPlaying == true
                self.controller.playPause()
                return wasPlaying ? "Paused" : "Playing"
            },
            ModuleAction(
                "Next Track",
                symbol: "forward.fill",
                keepsLauncherOpen: true,
                shortcut: .command("]")
            ) { [weak self] in
                self?.controller.nextTrack()
                return "Next track"
            },
            ModuleAction(
                "Previous Track",
                symbol: "backward.fill",
                keepsLauncherOpen: true,
                shortcut: .command("[")
            ) { [weak self] in
                self?.controller.previousTrack()
                return "Previous track"
            },
            ModuleAction("Show Mini Player", symbol: "pip.enter") { [weak self] in
                self?.miniPlayer.show()
                return nil
            },
            ModuleAction("Copy Spotify Link", symbol: "link", keepsLauncherOpen: true) { [weak self] in
                self?.controller.copyTrackLink() ?? "No track link"
            },
            ModuleAction("Open in Spotify", symbol: "arrow.up.forward.app") { [weak self] in
                self?.controller.openSpotify()
                return nil
            }
        ]

        return ModuleCommand(
            id: "now-playing",
            title: snapshot.trackName,
            subtitle: snapshot.subtitle,
            icon: .symbol(snapshot.isPlaying ? "music.note" : "pause.circle.fill", color),
            keywords: Self.baseKeywords + [snapshot.trackName, snapshot.artist, snapshot.album],
            action: .runInLauncher { [weak self] in
                self?.openPlayer()
                return nil
            }
        )
        .accessory(snapshot.isPlaying ? "Playing" : "Paused")
        .actionTitle("Open Player")
        .extraActions(extras)
        .card(id: "spotify-now-playing", height: 84) { [weak self] isSelected in
            AnyView(NowPlayingCardView(controller: controller, isSelected: isSelected) {
                self?.openPlayer()
            })
        }
    }

    nonisolated static func parseVolumeQuery(_ query: String) -> Int? {
        let pattern = #"^(?:spotify\s+)?vol(?:ume)?\s+(\d{1,3})%?$"#
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let value = Int(text[range]),
              (0...100).contains(value) else { return nil }
        return value
    }
}

@MainActor
private final class MenuTarget: NSObject {
    private let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func trigger() { run() }
}
