import SwiftUI
import XCastKit

struct NowPlayingCardView: View {
    @ObservedObject var controller: SpotifyController
    let isSelected: Bool
    let openPlayer: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var scrubFraction: Double?

    var body: some View {
        let snapshot = controller.snapshot
        let hasTrack = snapshot?.hasTrack == true
        let progress = scrubFraction ?? snapshot?.progress(at: controller.now) ?? 0
        let duration = snapshot?.duration ?? 0
        let elapsed = duration * progress

        ZStack {
            atmosphericBackdrop
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .fill(isSelected ? XCastSurface.selectionFill(for: colorScheme) : XCastSurface.wellFill(for: colorScheme))

            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    SpotifyArtworkView(artwork: controller.artwork, size: 58, cornerRadius: 11)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.14), radius: 8, y: 3)

                    VStack(alignment: .leading, spacing: 2.5) {
                        if let snapshot, hasTrack {
                            Text(snapshot.trackName)
                                .font(.system(size: 14.5, weight: .semibold))
                                .tracking(-0.15)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(snapshot.subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if duration > 0 {
                                HStack(spacing: 6) {
                                    if snapshot.isPlaying {
                                        XCastStatusDot(color: XCastStatus.nominal, size: 5.5)
                                    }
                                    Text("\(SpotifySnapshot.formatTime(elapsed)) / \(SpotifySnapshot.formatTime(duration))")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.top, 1.5)
                            }
                        } else {
                            Text("Now Playing")
                                .font(.system(size: 14.5, weight: .semibold))
                                .tracking(-0.15)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("Open Spotify to start listening")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let snapshot, hasTrack {
                        HStack(spacing: 6) {
                            MediaTransportButton(symbol: "backward.fill", help: "Previous Track", size: 30, iconSize: 11.5) {
                                controller.previousTrack()
                            }
                            MediaTransportButton(
                                symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                                help: snapshot.isPlaying ? "Pause" : "Play",
                                size: 36,
                                iconSize: 13.5,
                                prominent: true
                            ) {
                                controller.playPause()
                            }
                            MediaTransportButton(symbol: "forward.fill", help: "Next Track", size: 30, iconSize: 11.5) {
                                controller.nextTrack()
                            }
                        }
                    } else {
                        HStack(spacing: 5) {
                            Text("Open")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, hasTrack && duration > 0 ? 10 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let snapshot, hasTrack, duration > 0 {
                    PlayerSlider(
                        fraction: progress,
                        idleHeight: 3,
                        activeHeight: 4.5,
                        thumbSize: 9,
                        idleFillOpacity: 0.65,
                        activeFillOpacity: 0.95,
                        onChange: { scrubFraction = $0 },
                        onEnd: { target in
                            scrubFraction = nil
                            controller.seek(to: snapshot.duration * target)
                        }
                    )
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme), lineWidth: 0.5)
        )
        .padding(.vertical, 3)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var atmosphericBackdrop: some View {
        if let image = controller.artwork.currentImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .blur(radius: 42)
                .scaleEffect(1.25)
                .opacity(colorScheme == .dark ? 0.22 : 0.12)
                .allowsHitTesting(false)
        }
    }
}
