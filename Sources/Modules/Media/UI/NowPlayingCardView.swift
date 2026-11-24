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
        let remaining = max(0, duration - elapsed)

        ZStack {
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .fill(XCastSurface.elevated(for: colorScheme))
            artworkAura

            HStack(spacing: 16) {
                if hasTrack {
                    SpotifyArtworkView(artwork: controller.artwork, size: 80, cornerRadius: 12)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 12, y: 4)
                } else {
                    ZStack {
                        Circle()
                            .fill(XCastSurface.control(for: colorScheme))
                            .frame(width: 56, height: 56)
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    if let snapshot, hasTrack {
                        HStack(spacing: 7) {
                            if snapshot.isPlaying {
                                XCastStatusDot(color: XCastStatus.nominal, size: 6.5)
                            }
                            Text(snapshot.trackName)
                                .font(.system(size: 16, weight: .semibold))
                                .tracking(-0.25)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Text(snapshot.subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            .lineLimit(1)
                            .padding(.top, 2)

                        if duration > 0 {
                            VStack(spacing: 2) {
                                PlayerSlider(
                                    fraction: progress,
                                    idleHeight: 4,
                                    activeHeight: 6,
                                    thumbSize: 10,
                                    idleFillOpacity: 0.85,
                                    activeFillOpacity: 1.0,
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
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
                            }
                            .padding(.top, 10)
                        }
                    } else {
                        Text("Now Playing")
                            .font(.system(size: 16, weight: .semibold))
                            .tracking(-0.25)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("Start playback in Spotify to control it here")
                            .font(.system(size: 13))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme))
                            .lineLimit(1)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let snapshot, hasTrack {
                    HStack(spacing: 8) {
                        MediaTransportButton(symbol: "backward.fill", help: "Previous Track", size: 34, iconSize: 13) {
                            controller.previousTrack()
                        }
                        MediaTransportButton(
                            symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                            help: snapshot.isPlaying ? "Pause" : "Play",
                            size: 44,
                            iconSize: 16,
                            prominent: true
                        ) {
                            controller.playPause()
                        }
                        MediaTransportButton(symbol: "forward.fill", help: "Next Track", size: 34, iconSize: 13) {
                            controller.nextTrack()
                        }
                    }
                } else {
                    Button {
                        controller.openSpotify()
                    } label: {
                        Text("Open Spotify")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(
                                Capsule()
                                    .fill(XCastSurface.invertedFill(for: colorScheme))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous))
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.26 : 0.06),
            radius: colorScheme == .dark ? 12 : 10,
            y: colorScheme == .dark ? 4 : 3
        )
        .overlay(
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
                .strokeBorder(
                    isSelected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme),
                    lineWidth: isSelected ? 0.75 : 0.5
                )
        )
        .padding(.vertical, 4)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var artworkAura: some View {
        if let image = controller.artwork.currentImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .blur(radius: 48)
                .scaleEffect(1.2)
                .opacity(colorScheme == .dark ? 0.26 : 0.14)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: 0.0),
                            .init(color: .white.opacity(0.35), location: 0.35),
                            .init(color: .clear, location: 0.72)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .allowsHitTesting(false)
        }
    }
}
