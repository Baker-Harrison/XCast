import AppKit
import SwiftUI

struct SpotifyPlayerView: View {
    @ObservedObject var controller: SpotifyController

    @Environment(\.colorScheme) private var colorScheme
    @State private var scrubFraction: Double?
    @State private var volumeFraction: Double?
    @State private var isVolumePopoverOpen = false

    var body: some View {
        ZStack {
            if let snapshot = controller.snapshot, snapshot.hasTrack {
                artworkBackdrop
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

    private var artworkBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                if let image = controller.artwork.currentImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .transition(.opacity.animation(.easeOut(duration: 0.25)))

                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 26)
                        .scaleEffect(1.08)
                        .clipped()
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.36),
                                    .init(color: .white.opacity(0.75), location: 0.62),
                                    .init(color: .white, location: 0.85)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                } else {
                    LinearGradient(
                        colors: [Color(white: 0.16), Color(white: 0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.28),
                        .init(color: .black.opacity(0.38), location: 0.54),
                        .init(color: .black.opacity(0.74), location: 0.76),
                        .init(color: .black.opacity(0.90), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .allowsHitTesting(false)
    }

    private func activePlayer(_ snapshot: SpotifySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                trackMetadata(snapshot)
                scrubber(snapshot)
                transportRow(snapshot)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func trackMetadata(_ snapshot: SpotifySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(snapshot.trackName)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.35)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.28), radius: 6, y: 1)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !snapshot.artist.isEmpty {
                Text(snapshot.artist)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(1)
            }
            if !snapshot.album.isEmpty {
                Text(snapshot.album)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func scrubber(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = scrubFraction ?? snapshot.progress(at: controller.now)
        let elapsed = snapshot.duration * fraction
        let remaining = max(0, snapshot.duration - elapsed)

        return VStack(spacing: 5) {
            PlayerSlider(
                fraction: fraction,
                idleHeight: 4,
                activeHeight: 6,
                thumbSize: 11,
                idleFillOpacity: 0.85,
                activeFillOpacity: 1.0,
                onDarkSurface: true,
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
            .foregroundStyle(Color.white.opacity(0.64))
        }
    }

    private func transportRow(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let percent = Int((fraction * 100).rounded())

        return HStack(spacing: 0) {
            HStack(spacing: 4) {
                PlayerToggleButton(
                    symbol: "shuffle",
                    isActive: snapshot.isShuffling,
                    help: snapshot.isShuffling ? "Disable Shuffle (S)" : "Enable Shuffle (S)",
                    onDarkSurface: true
                ) {
                    _ = controller.toggleShuffle()
                }
                PlayerToggleButton(
                    symbol: "repeat",
                    isActive: snapshot.isRepeating,
                    help: snapshot.isRepeating ? "Disable Repeat (R)" : "Enable Repeat (R)",
                    onDarkSurface: true
                ) {
                    _ = controller.toggleRepeat()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 16) {
                MediaTransportButton(
                    symbol: "backward.fill",
                    help: "Previous Track (⌘←)",
                    size: 36,
                    iconSize: 16,
                    onDarkSurface: true
                ) {
                    controller.previousTrack()
                }
                MediaTransportButton(
                    symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                    help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)",
                    size: 50,
                    iconSize: 19,
                    prominent: true,
                    onDarkSurface: true
                ) {
                    controller.playPause()
                }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                MediaTransportButton(
                    symbol: "forward.fill",
                    help: "Next Track (⌘→)",
                    size: 36,
                    iconSize: 16,
                    onDarkSurface: true
                ) {
                    controller.nextTrack()
                }
            }

            HStack(spacing: 0) {
                PlayerIconButton(
                    symbol: volumeSymbol(for: percent),
                    help: "Volume (\(percent)%)",
                    onDarkSurface: true
                ) {
                    isVolumePopoverOpen.toggle()
                }
                .popover(isPresented: $isVolumePopoverOpen, arrowEdge: .top) {
                    volumePopover(fraction: fraction, percent: percent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func volumePopover(fraction: Double, percent: Int) -> some View {
        HStack(spacing: 10) {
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
                idleHeight: 4,
                activeHeight: 5.5,
                thumbSize: 10,
                idleFillOpacity: 0.65,
                activeFillOpacity: 0.90,
                onChange: { next in
                    volumeFraction = next
                    controller.setVolume(Int((next * 100).rounded()))
                },
                onEnd: { next in
                    volumeFraction = nil
                    controller.setVolume(Int((next * 100).rounded()))
                }
            )
            .frame(width: 128)

            Text("\(percent)%")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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
                    .frame(maxWidth: 260)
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
