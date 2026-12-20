import AppKit
import SwiftUI
import XCastKit

struct MediaWorkspaceView: View {
    @ObservedObject var controller: SpotifyController
    let popOut: () -> Void
    let settings: () -> Void
    @State private var showsOptions = false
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
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text(snapshot.trackName)
                .font(.system(size: 23, weight: .bold)).tracking(-0.6).lineLimit(2)
            if !snapshot.artist.isEmpty {
                Text(snapshot.artist).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76)).lineLimit(1).padding(.top, 4)
            }
            PlaybackScrubberView(snapshot: snapshot, clock: controller.clock, thumbSize: 11,
                                 idleFillOpacity: 0.9, activeFillOpacity: 1, timeFontSize: 12, spacing: 2) {
                controller.seek(to: $0)
            }
            .padding(.top, 12)
            MediaTransportControls(controller: controller, isPlaying: snapshot.isPlaying, spacing: 19,
                                   sideSize: 40, sideIconSize: 18, primarySize: 50, primaryIconSize: 21)
                .frame(maxWidth: .infinity).padding(.top, 13)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlbumCoverBackground(artwork: controller.artwork) }
        .overlay(alignment: .topTrailing) { options(snapshot) }
        .environment(\.colorScheme, .dark)
    }

    private func options(_ snapshot: SpotifySnapshot) -> some View {
        let volume = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let volumePercent = Int((volume * 100).rounded())
        return VStack(alignment: .trailing, spacing: 8) {
            Button { showsOptions.toggle() } label: {
                Image(systemName: showsOptions ? "xmark" : "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 32, height: 32)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("Playback Options")
            if showsOptions {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        PlayerToggleButton(symbol: "shuffle", isActive: snapshot.isShuffling,
                                           help: snapshot.isShuffling ? "Disable Shuffle" : "Enable Shuffle") { _ = controller.toggleShuffle() }
                        PlayerToggleButton(symbol: "repeat", isActive: snapshot.isRepeating,
                                           help: snapshot.isRepeating ? "Disable Repeat" : "Enable Repeat") { _ = controller.toggleRepeat() }
                        PlayerIconButton(symbol: "pip.enter", help: "Mini player") { finish(); popOut() }
                        PlayerIconButton(symbol: "arrow.up.forward.app", help: "Open in Spotify") { controller.openSpotify() }
                        PlayerIconButton(symbol: "gearshape", help: "Media Settings", action: settings)
                    }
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
                }
                .frame(width: 204).padding(14)
                .background(XCastSurface.elevated(for: .dark), in: RoundedRectangle(cornerRadius: 16))
                .transition(.opacity)
            }
        }
        .padding(14)
        .animation(.easeOut(duration: 0.12), value: showsOptions)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            PlayerIconButton(symbol: "gearshape", help: "Media Settings", action: settings).padding(14)
        }
    }

    private func volumeSymbol(for percent: Int) -> String {
        if percent == 0 { return "speaker.slash.fill" }
        if percent < 35 { return "speaker.wave.1.fill" }
        return percent < 70 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}

private struct AlbumCoverBackground: View {
    @ObservedObject var artwork: ArtworkCache

    var body: some View {
        Color(white: 0.12)
            .overlay {
                if let image = artwork.currentImage {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                        .id(ObjectIdentifier(image)).transition(.opacity)
                } else {
                    Image(systemName: "music.note").font(.system(size: 68))
                        .foregroundStyle(.secondary).offset(y: -80)
                }
            }
            .clipped()
            .animation(.easeOut(duration: 0.16), value: artwork.currentImage.map(ObjectIdentifier.init))
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.1), location: 0),
                    .init(color: .black.opacity(0.08), location: 0.3),
                    .init(color: .black.opacity(0.76), location: 0.58),
                    .init(color: Color(white: 0.055), location: 0.95)
                ], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }
}
