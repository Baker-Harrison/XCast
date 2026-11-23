import AppKit
import SwiftUI

struct SpotifyPlayerView: View {
    @ObservedObject var controller: SpotifyController
    let onPopOut: () -> Void

    @State private var scrubFraction: Double?
    @State private var isScrubberHovered = false
    @State private var volumeFraction: Double?
    @State private var isVolumeHovered = false

    var body: some View {
        ZStack {
            backdrop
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
    private var backdrop: some View {
        if let image = controller.artwork.currentImage {
            ZStack {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .scaleEffect(1.35)
                    .blur(radius: 64)
                    .saturation(1.25)
                LinearGradient(
                    colors: [Color.black.opacity(0.46), Color.black.opacity(0.68)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .allowsHitTesting(false)
        } else {
            LinearGradient(
                colors: [Color.black.opacity(0.28), Color.black.opacity(0.48)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func activePlayer(_ snapshot: SpotifySnapshot) -> some View {
        HStack(spacing: 30) {
            SpotifyArtworkView(artwork: controller.artwork, size: 216, cornerRadius: 16)
                .shadow(color: .black.opacity(0.48), radius: 28, y: 14)
                .scaleEffect(snapshot.isPlaying ? 1.0 : 0.94)
                .animation(.spring(response: 0.36, dampingFraction: 0.78), value: snapshot.isPlaying)

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(snapshot.trackName)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if !snapshot.artist.isEmpty {
                        Text(snapshot.artist)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(1)
                    }
                    if !snapshot.album.isEmpty {
                        Text(snapshot.album)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 18)

                scrubber(snapshot)

                Spacer(minLength: 16)

                HStack(spacing: 12) {
                    MediaTransportButton(
                        symbol: "shuffle",
                        help: snapshot.isShuffling ? "Disable Shuffle (S)" : "Enable Shuffle (S)",
                        size: 32,
                        iconSize: 12.5,
                        active: snapshot.isShuffling,
                        onDarkSurface: true
                    ) {
                        _ = controller.toggleShuffle()
                    }
                    Spacer(minLength: 0)
                    MediaTransportButton(
                        symbol: "backward.fill",
                        help: "Previous Track (⌘←)",
                        size: 38,
                        iconSize: 15,
                        onDarkSurface: true
                    ) {
                        controller.previousTrack()
                    }
                    MediaTransportButton(
                        symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                        help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)",
                        size: 52,
                        iconSize: 20,
                        prominent: true,
                        onDarkSurface: true
                    ) {
                        controller.playPause()
                    }
                    MediaTransportButton(
                        symbol: "forward.fill",
                        help: "Next Track (⌘→)",
                        size: 38,
                        iconSize: 15,
                        onDarkSurface: true
                    ) {
                        controller.nextTrack()
                    }
                    Spacer(minLength: 0)
                    MediaTransportButton(
                        symbol: "repeat",
                        help: snapshot.isRepeating ? "Disable Repeat (R)" : "Enable Repeat (R)",
                        size: 32,
                        iconSize: 12.5,
                        active: snapshot.isRepeating,
                        onDarkSurface: true
                    ) {
                        _ = controller.toggleRepeat()
                    }
                }

                Spacer(minLength: 16)

                bottomBar(snapshot)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 236)
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 28)
    }

    private func scrubber(_ snapshot: SpotifySnapshot) -> some View {
        let liveFraction = snapshot.progress(at: controller.now)
        let fraction = scrubFraction ?? liveFraction
        let elapsed = snapshot.duration * fraction
        let remaining = max(0, snapshot.duration - elapsed)
        let active = scrubFraction != nil || isScrubberHovered

        return VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.2))
                        .frame(height: active ? 6 : 4)
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.96 : 0.82))
                        .frame(width: max(0, geo.size.width * fraction), height: active ? 6 : 4)
                    if active {
                        Circle()
                            .fill(Color.white)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                            .frame(width: 12, height: 12)
                            .offset(x: max(0, min(geo.size.width - 12, geo.size.width * fraction - 6)))
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard geo.size.width > 0 else { return }
                            scrubFraction = min(max(value.location.x / geo.size.width, 0), 1)
                        }
                        .onEnded { value in
                            guard geo.size.width > 0 else { return }
                            let target = min(max(value.location.x / geo.size.width, 0), 1)
                            scrubFraction = nil
                            controller.seek(to: snapshot.duration * target)
                        }
                )
            }
            .frame(height: 14)
            .onHover { isScrubberHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: active)

            HStack {
                Text(SpotifySnapshot.formatTime(elapsed))
                Spacer()
                Text("-\(SpotifySnapshot.formatTime(remaining))")
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Color.white.opacity(0.58))
        }
    }

    private func bottomBar(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let currentVolume = Int((fraction * 100).rounded())
        let speakerSymbol = currentVolume == 0 ? "speaker.slash.fill" : (currentVolume < 50 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
        let active = volumeFraction != nil || isVolumeHovered

        return HStack(spacing: 10) {
            Button {
                _ = controller.toggleMute()
            } label: {
                Image(systemName: speakerSymbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .help("Mute / Unmute (M)")

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.2))
                        .frame(height: active ? 5 : 3.5)
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.94 : 0.72))
                        .frame(width: max(0, geo.size.width * fraction), height: active ? 5 : 3.5)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard geo.size.width > 0 else { return }
                            let next = min(max(value.location.x / geo.size.width, 0), 1)
                            volumeFraction = next
                            controller.setVolume(Int((next * 100).rounded()))
                        }
                        .onEnded { value in
                            guard geo.size.width > 0 else { return }
                            let next = min(max(value.location.x / geo.size.width, 0), 1)
                            volumeFraction = nil
                            controller.setVolume(Int((next * 100).rounded()))
                        }
                )
            }
            .frame(height: 14)
            .onHover { isVolumeHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: active)

            HStack(spacing: 4) {
                MediaTransportButton(symbol: "pip.enter", help: "Pop Out Mini Player (P)", size: 28, iconSize: 11.5, onDarkSurface: true, action: onPopOut)
                MediaTransportButton(symbol: "arrow.up.forward.app", help: "Open Spotify (O)", size: 28, iconSize: 11.5, onDarkSurface: true) {
                    controller.openSpotify()
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            SpotifyArtworkView(artwork: controller.artwork, size: 96, cornerRadius: 20)
                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
            VStack(spacing: 5) {
                Text("Nothing Playing")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Play a song in Spotify to see album art and live controls here.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            HStack(spacing: 10) {
                Button {
                    controller.openSpotify()
                } label: {
                    Label("Open Spotify", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)

                Button {
                    controller.playPause()
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(28)
    }
}
