import SwiftUI

struct NowPlayingCardView: View {
    @ObservedObject var controller: SpotifyController
    let isSelected: Bool
    let openPlayer: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                SpotifyArtworkView(artwork: controller.artwork, size: 50, cornerRadius: 9)
                    .shadow(color: .black.opacity(0.24), radius: 6, y: 2)

                VStack(alignment: .leading, spacing: 3) {
                    if let snapshot = controller.snapshot, snapshot.hasTrack {
                        Text(snapshot.trackName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(snapshot.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Now Playing")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("Open Spotify to start listening")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let snapshot = controller.snapshot, snapshot.hasTrack {
                    HStack(spacing: 4) {
                        MediaTransportButton(symbol: "backward.fill", help: "Previous Track", size: 28, iconSize: 11) {
                            controller.previousTrack()
                        }
                        MediaTransportButton(
                            symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                            help: snapshot.isPlaying ? "Pause" : "Play",
                            size: 32,
                            iconSize: 12.5,
                            prominent: true
                        ) {
                            controller.playPause()
                        }
                        MediaTransportButton(symbol: "forward.fill", help: "Next Track", size: 28, iconSize: 11) {
                            controller.nextTrack()
                        }
                    }
                } else {
                    HStack(spacing: 5) {
                        Text("Open")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let snapshot = controller.snapshot, snapshot.hasTrack, snapshot.duration > 0 {
                let fraction = snapshot.progress(at: controller.now)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.primary.opacity(0.06))
                        Rectangle()
                            .fill(Color.primary.opacity(0.42))
                            .frame(width: max(0, geo.size.width * fraction))
                    }
                }
                .frame(height: 2.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.095) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isSelected ? Color.primary.opacity(0.18) : Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .padding(.vertical, 2)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }
}
