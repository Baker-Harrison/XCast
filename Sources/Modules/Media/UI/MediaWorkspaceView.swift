import AppKit
import SwiftUI
import XCastKit

struct MediaWorkspaceView: View {
    @ObservedObject var controller: SpotifyController
    var popOut: () -> Void = {}
    @Environment(\.finishWorkspace) private var finish
    @State private var volumeFraction: Double?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let snapshot = controller.snapshot, snapshot.hasTrack { activeContent(snapshot) } else { emptyContent }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    private func activeContent(_ snapshot: SpotifySnapshot) -> some View {
        let volume = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let volumePercent = Int((volume * 100).rounded())
        return HStack(spacing: 21) {
            ZStack {
                ArtworkBackdropView(artwork: controller.artwork, blurRadius: 23, opacity: 0.24, size: 158)
                SpotifyArtworkView(artwork: controller.artwork, size: 156, cornerRadius: 16)
                    .shadow(color: .black.opacity(0.30), radius: 13, y: 6)
            }
            .frame(width: 160, height: 160)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.trackName).font(.system(size: 20, weight: .bold)).tracking(-0.3).foregroundStyle(.primary).lineLimit(2)
                    if !snapshot.artist.isEmpty {
                        Text(snapshot.artist).font(.system(size: 14.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if snapshot.album != snapshot.trackName && !snapshot.album.isEmpty {
                        Text(snapshot.album).font(.system(size: 12)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }

                PlaybackScrubberView(snapshot: snapshot, clock: controller.clock, thumbSize: 11,
                                     idleFillOpacity: 0.72, activeFillOpacity: 0.95, timeFontSize: 11, spacing: 6) {
                    controller.seek(to: $0)
                }
                .padding(.top, 12)

                HStack(spacing: 0) {
                    HStack(spacing: 4) {
                        PlayerToggleButton(symbol: "shuffle", isActive: snapshot.isShuffling,
                                           help: snapshot.isShuffling ? "Disable Shuffle" : "Enable Shuffle") { _ = controller.toggleShuffle() }
                        PlayerToggleButton(symbol: "repeat", isActive: snapshot.isRepeating,
                                           help: snapshot.isRepeating ? "Disable Repeat" : "Enable Repeat") { _ = controller.toggleRepeat() }
                    }
                    Spacer()
                    MediaTransportControls(controller: controller, isPlaying: snapshot.isPlaying, spacing: 10,
                                           sideSize: 34, sideIconSize: 14, primarySize: 40, primaryIconSize: 17, includeShortcutHints: false)
                    Spacer()
                    PlayerIconButton(symbol: "pip.enter", help: "Mini player") { finish(); popOut() }
                    PlayerIconButton(symbol: "arrow.up.forward.app", help: "Open in Spotify") { controller.openSpotify() }
                }
                .padding(.top, 9)

                XCastHairline().padding(.top, 10)

                HStack(spacing: 10) {
                    Button { _ = controller.toggleMute() } label: {
                        Image(systemName: volumeSymbol(for: volumePercent)).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(volumePercent == 0 ? .tertiary : .secondary).frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain).help("Mute / Unmute")
                    PlayerSlider(fraction: volume, idleHeight: 3.5, activeHeight: 5, thumbSize: 9,
                                 idleFillOpacity: 0.55, activeFillOpacity: 0.85,
                                 onChange: { volumeFraction = $0; controller.setVolume(Int(($0 * 100).rounded()), immediate: false) },
                                 onEnd: { volumeFraction = nil; controller.setVolume(Int(($0 * 100).rounded()), immediate: true) })
                    Text("\(volumePercent)%").font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.tertiary).frame(width: 34, alignment: .trailing)
                }
                .padding(.top, 12)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 22).padding(.vertical, 10)
    }

    private var emptyContent: some View {
        VStack(spacing: 16) {
            SpotifyArtworkView(artwork: controller.artwork, size: 88, cornerRadius: 18)
            VStack(spacing: 4) {
                Text("Nothing Playing").font(.system(size: 16, weight: .semibold))
                Text("Start a track in Spotify to control playback here.").font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
            Button { controller.openSpotify() } label: {
                Text("Open Spotify").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Capsule().fill(XCastSurface.invertedFill(for: colorScheme)))
            }
            .buttonStyle(.plain)
        }
    }

    private func volumeSymbol(for percent: Int) -> String {
        if percent == 0 { return "speaker.slash.fill" }
        if percent < 35 { return "speaker.wave.1.fill" }
        return percent < 70 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}
