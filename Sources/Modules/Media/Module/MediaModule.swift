import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class MediaModule: XCastModule {
    public let id = "media"
    public let name = "Now Playing"
    public let summary = "Always-on Now Playing card and full-screen Spotify player with album art and playback controls."
    public let symbol = "music.note"
    public let color = spotifyGreen

    let context: ModuleContext
    public let controller: SpotifyController
    private lazy var miniPlayer = SpotifyMiniPlayer(controller: controller) { [weak self] in self?.openPlayer() }

    public convenience init(context: ModuleContext) {
        self.init(context: context, bridge: AppleScriptSpotifyBridge())
    }

    public init(context: ModuleContext, bridge: SpotifyBridging) {
        self.context = context
        self.controller = SpotifyController(bridge: bridge, context: context, moduleID: "media")
    }

    public func start() { controller.start() }
    public func stop() { miniPlayer.hide(); controller.stop() }
    public func releaseMemory() { controller.releaseMemory() }
    public func commands() -> [ModuleCommand] { [] }
    public func settingsView() -> AnyView? { AnyView(MediaSettingsView(controller: controller)) }

    public func launcherHighlights() -> [ModuleCommand] {
        controller.settings.showNowPlayingHighlight ? [nowPlayingCommand()] : []
    }

    public func results(for query: String) -> [ModuleCommand] {
        let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return [] }
        let matchesTrigger = ["now playing", "spotify", "music", "media", "player"].contains { $0.contains(lower) || lower.contains($0) }
        let matchesTrack = controller.snapshot.map { $0.trackName.lowercased().contains(lower) || $0.artist.lowercased().contains(lower) } ?? false
        return (matchesTrigger || matchesTrack) ? [nowPlayingCommand()] : []
    }

    public func menuItems() -> [NSMenuItem] {
        let title = controller.snapshot.flatMap { $0.hasTrack ? "\($0.isPlaying ? "Pause" : "Play"): \(SpotifyController.menuBarLabel(for: $0))" : nil } ?? "Open Now Playing"
        let item = NSMenuItem(title: title, action: #selector(MenuTarget.trigger), keyEquivalent: "")
        let target = MenuTarget { [weak self] in
            guard let self else { return }
            if self.controller.snapshot?.hasTrack == true { self.controller.playPause() } else { self.openPlayer() }
        }
        item.target = target
        item.representedObject = target
        return [item]
    }

    public func livePills() -> [ModuleLivePill] {
        guard let snapshot = controller.snapshot, snapshot.hasTrack else { return [] }
        return [ModuleLivePill(
            id: "media-now-playing", moduleID: id, title: snapshot.trackName,
            subtitle: snapshot.artist.isEmpty ? "Spotify" : snapshot.artist,
            symbol: snapshot.isPlaying ? "waveform" : "music.note", tint: XCastAccent.media, priority: 40,
            openAction: { [weak self] in guard let self else { return }; self.context.host.openWorkspace(self.id) },
            quickAction: { [weak self] in
                guard let self else { return nil }
                let wasPlaying = self.controller.snapshot?.isPlaying == true
                self.controller.playPause()
                return wasPlaying ? "Paused" : "Playing"
            },
            quickActionSymbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
            quickActionHelp: snapshot.isPlaying ? "Pause" : "Play"
        )]
    }

    public func workspace() -> ModuleWorkspace? {
        let controller = self.controller
        return ModuleWorkspace(
            id: id, title: "Now Playing", symbol: symbol, tint: XCastAccent.media,
            subtitle: "Spotify playback, scrubber and volume",
            footerHints: [
                HostedEditor.FooterHint(keys: "Space", label: "Play / Pause"),
                HostedEditor.FooterHint(keys: "⌘← →", label: "Track"),
                HostedEditor.FooterHint(keys: "S / R", label: "Shuffle / Repeat")
            ],
            handleKey: { event in
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
                if event.keyCode == 49 && flags.isEmpty { controller.playPause(); return true }
                if event.keyCode == 123 && flags == .command { controller.previousTrack(); return true }
                if event.keyCode == 124 && flags == .command { controller.nextTrack(); return true }
                if chars == "s" && flags.isEmpty { _ = controller.toggleShuffle(); return true }
                if chars == "r" && flags.isEmpty { _ = controller.toggleRepeat(); return true }
                if chars == "m" && flags.isEmpty { _ = controller.toggleMute(); return true }
                return false
            },
            makeView: { AnyView(MediaWorkspaceView(controller: controller)) }
        )
    }

    public func openPlayer() {
        miniPlayer.hide()
        controller.refreshNow()
        context.host.openWorkspace(id)
    }

    private func nowPlayingCommand() -> ModuleCommand {
        let controller = self.controller
        let snapshot = controller.snapshot
        let isPlaying = snapshot?.isPlaying == true
        let hasTrack = snapshot?.hasTrack == true
        let extras: [ModuleAction] = [
            ModuleAction(isPlaying ? "Pause" : "Play", symbol: isPlaying ? "pause.fill" : "play.fill",
                         keepsLauncherOpen: true, shortcut: .command("p")) { [weak self] in
                guard let self else { return nil }
                let wasPlaying = self.controller.snapshot?.isPlaying == true
                self.controller.playPause()
                return wasPlaying ? "Paused" : "Playing"
            },
            ModuleAction("Next Track", symbol: "forward.fill", keepsLauncherOpen: true, shortcut: .command("]")) { [weak self] in
                self?.controller.nextTrack(); return "Next track"
            },
            ModuleAction("Previous Track", symbol: "backward.fill", keepsLauncherOpen: true, shortcut: .command("[")) { [weak self] in
                self?.controller.previousTrack(); return "Previous track"
            },
            ModuleAction("Pop Out Mini Player", symbol: "pip.enter") { [weak self] in self?.miniPlayer.show(); return nil },
            ModuleAction("Open in Spotify", symbol: "arrow.up.forward.app") { [weak self] in self?.controller.openSpotify(); return nil }
        ]
        return ModuleCommand(
            id: "now-playing", title: hasTrack ? (snapshot?.trackName ?? "Now Playing") : "Now Playing",
            subtitle: hasTrack ? snapshot?.subtitle : "Open Spotify to start listening",
            icon: .symbol(isPlaying ? "music.note" : "play.circle.fill", color),
            keywords: ["now playing", "spotify", "music", "media", "player", snapshot?.trackName ?? "", snapshot?.artist ?? ""],
            action: .runInLauncher { [weak self] in self?.openPlayer(); return nil }
        )
        .accessory(isPlaying ? "Playing" : nil)
        .actionTitle("Open Player")
        .extraActions(extras)
        .card(id: "spotify-now-playing", height: 118) { AnyView(NowPlayingCardView(controller: controller, isSelected: $0)) }
    }
}

@MainActor
private final class MenuTarget: NSObject {
    private let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func trigger() { run() }
}
