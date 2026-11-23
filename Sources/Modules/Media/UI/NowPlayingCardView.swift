import SwiftUI

struct NowPlayingCardView: View {
    @ObservedObject var controller: SpotifyController
    let isSelected: Bool
    let openPlayer: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            SpotifyArtworkView(artwork: controller.artwork, size: 58, cornerRadius: 9)
                .shadow(color: .black.opacity(0.24), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(controller.snapshot?.trackName ?? "Spotify")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let state = controller.snapshot?.state {
                        Text(state == .playing ? "Playing" : "Paused")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(state == .playing ? spotifyGreen : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(state == .playing ? spotifyGreen.opacity(0.16) : Color.primary.opacity(0.08))
                            )
                    }
                }
                Text(controller.snapshot?.subtitle ?? "Open Spotify to play music")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                progressBar
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                MediaTransportButton(symbol: "backward.fill", help: "Previous Track", size: 28, iconSize: 11) {
                    controller.previousTrack()
                }
                MediaTransportButton(
                    symbol: controller.snapshot?.isPlaying == true ? "pause.fill" : "play.fill",
                    help: controller.snapshot?.isPlaying == true ? "Pause" : "Play",
                    size: 34,
                    iconSize: 13.5,
                    prominent: true
                ) {
                    controller.playPause()
                }
                MediaTransportButton(symbol: "forward.fill", help: "Next Track", size: 28, iconSize: 11) {
                    controller.nextTrack()
                }
                MediaTransportButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Open Spotify Player", size: 28, iconSize: 10.5) {
                    openPlayer()
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.09) : Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isSelected ? spotifyGreen.opacity(0.42) : Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .padding(.vertical, 2)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var progressBar: some View {
        if let snapshot = controller.snapshot, snapshot.duration > 0 {
            let elapsed = snapshot.interpolatedPosition(at: controller.now)
            let fraction = snapshot.progress(at: controller.now)
            HStack(spacing: 6) {
                Text(SpotifySnapshot.formatTime(elapsed))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                        Capsule()
                            .fill(spotifyGreen)
                            .frame(width: max(0, geo.size.width * fraction))
                    }
                }
                .frame(height: 3.5)
                Text(SpotifySnapshot.formatTime(snapshot.duration))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 2)
        }
    }
}
