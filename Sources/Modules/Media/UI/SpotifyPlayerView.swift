import AppKit
import SwiftUI

struct SpotifyPlayerView: View {
    @ObservedObject var controller: SpotifyController
    let onPopOut: () -> Void
    let onCopyLink: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var scrubFraction: Double?
    @State private var volumeFraction: Double?

    var body: some View {
        ZStack {
            ambientTint
            if let snapshot = controller.snapshot, snapshot.hasTrack {
                activePlayer(snapshot)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var ambientTint: some View {
        if let image = controller.artwork.currentImage {
            GeometryReader { geo in
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1.35)
                    .blur(radius: 84)
                    .saturation(colorScheme == .dark ? 1.3 : 1.15)
                    .opacity(colorScheme == .dark ? 0.20 : 0.10)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white.opacity(0.45), location: 0.55),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .allowsHitTesting(false)
        }
    }

    private func activePlayer(_ snapshot: SpotifySnapshot) -> some View {
        HStack(spacing: 34) {
            artworkStage(isPlaying: snapshot.isPlaying)

            VStack(alignment: .leading, spacing: 0) {
                headerStrip(snapshot)
                Spacer(minLength: 14)
                trackMetadata(snapshot)
                Spacer(minLength: 18)
                scrubber(snapshot)
                Spacer(minLength: 14)
                transportRow(snapshot)
                Spacer(minLength: 16)
                volumeBar(snapshot)
            }
            .frame(maxWidth: .infinity, maxHeight: 248, alignment: .leading)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func artworkStage(isPlaying: Bool) -> some View {
        let shadowOpacity = colorScheme == .dark ? 0.44 : 0.18
        let contactOpacity = colorScheme == .dark ? 0.28 : 0.10
        return SpotifyArtworkView(artwork: controller.artwork, size: 248, cornerRadius: 16)
            .shadow(color: .black.opacity(shadowOpacity), radius: 26, y: 12)
            .shadow(color: .black.opacity(contactOpacity), radius: 4, y: 2)
            .scaleEffect(isPlaying ? 1.0 : 0.96)
            .animation(.spring(response: 0.36, dampingFraction: 0.82), value: isPlaying)
    }

    private func headerStrip(_ snapshot: SpotifySnapshot) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(snapshot.isPlaying ? spotifyGreen : Color.secondary.opacity(0.45))
                    .frame(width: 6.5, height: 6.5)
                Text(snapshot.isPlaying ? "Playing" : "Paused")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("·")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.quaternary)
                Text("Spotify")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 12)

            HStack(spacing: 4) {
                if snapshot.webURL != nil {
                    PlayerIconButton(symbol: "link", help: "Copy Spotify Link (⌘C)", action: onCopyLink)
                }
                PlayerIconButton(symbol: "pip.enter", help: "Mini Player (P)", action: onPopOut)
                PlayerIconButton(symbol: "arrow.up.forward.app", help: "Open in Spotify (O)") {
                    controller.openSpotify()
                }
            }
        }
    }

    private func trackMetadata(_ snapshot: SpotifySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snapshot.trackName)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !snapshot.artist.isEmpty {
                Text(snapshot.artist)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if !snapshot.album.isEmpty {
                Text(snapshot.album)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func scrubber(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = scrubFraction ?? snapshot.progress(at: controller.now)
        let elapsed = snapshot.duration * fraction
        let remaining = max(0, snapshot.duration - elapsed)

        return VStack(spacing: 6) {
            PlayerSlider(
                fraction: fraction,
                idleHeight: 4,
                activeHeight: 6,
                thumbSize: 11,
                idleFillOpacity: 0.72,
                activeFillOpacity: 0.90,
                onChange: { scrubFraction = $0 },
                onEnd: { target in
                    scrubFraction = nil
                    controller.seek(to: snapshot.duration * target)
                }
            )
            HStack {
                Text(SpotifySnapshot.formatTime(elapsed))
                Spacer()
                Text("-\(SpotifySnapshot.formatTime(remaining))")
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.tertiary)
        }
    }

    private func transportRow(_ snapshot: SpotifySnapshot) -> some View {
        HStack(spacing: 0) {
            PlayerToggleButton(
                symbol: "shuffle",
                isActive: snapshot.isShuffling,
                help: snapshot.isShuffling ? "Disable Shuffle (S)" : "Enable Shuffle (S)"
            ) {
                _ = controller.toggleShuffle()
            }

            Spacer()

            HStack(spacing: 20) {
                MediaTransportButton(symbol: "backward.fill", help: "Previous Track (⌘←)", size: 38, iconSize: 16) {
                    controller.previousTrack()
                }
                MediaTransportButton(
                    symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                    help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)",
                    size: 46,
                    iconSize: 18,
                    prominent: true
                ) {
                    controller.playPause()
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.14), radius: 8, y: 3)
                MediaTransportButton(symbol: "forward.fill", help: "Next Track (⌘→)", size: 38, iconSize: 16) {
                    controller.nextTrack()
                }
            }

            Spacer()

            PlayerToggleButton(
                symbol: "repeat",
                isActive: snapshot.isRepeating,
                help: snapshot.isRepeating ? "Disable Repeat (R)" : "Enable Repeat (R)"
            ) {
                _ = controller.toggleRepeat()
            }
        }
    }

    private func volumeBar(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let percent = Int((fraction * 100).rounded())

        return HStack(spacing: 10) {
            Button {
                _ = controller.toggleMute()
            } label: {
                Image(systemName: volumeSymbol(for: percent))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(percent == 0 ? .tertiary : .secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Mute / Unmute (M)")

            PlayerSlider(
                fraction: fraction,
                idleHeight: 3.5,
                activeHeight: 5,
                thumbSize: 10,
                idleFillOpacity: 0.50,
                activeFillOpacity: 0.80,
                onChange: { next in
                    volumeFraction = next
                    controller.setVolume(Int((next * 100).rounded()))
                },
                onEnd: { next in
                    volumeFraction = nil
                    controller.setVolume(Int((next * 100).rounded()))
                }
            )

            Text("\(percent)%")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(width: 32, alignment: .trailing)
        }
    }

    private func volumeSymbol(for percent: Int) -> String {
        if percent == 0 { return "speaker.slash.fill" }
        if percent < 35 { return "speaker.wave.1.fill" }
        if percent < 70 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            SpotifyArtworkView(artwork: controller.artwork, size: 92, cornerRadius: 20)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 16, y: 6)
            VStack(spacing: 5) {
                Text("Nothing Playing")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text("Start a track in Spotify to control playback here.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            Button {
                controller.openSpotify()
            } label: {
                Text("Open Spotify")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.primary))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            }
            .buttonStyle(.plain)
        }
        .padding(32)
    }
}
