import SwiftUI
import XCastKit

struct NowPlayingCardView: View {
    @ObservedObject var controller: SpotifyController
    let isSelected: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let snapshot = controller.snapshot
        let hasTrack = snapshot?.hasTrack == true
        ZStack {
            RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous).fill(XCastSurface.elevated(for: colorScheme))
            ArtworkBackdropView(artwork: controller.artwork, blurRadius: 48,
                                opacity: colorScheme == .dark ? 0.26 : 0.14, scale: 1.2, leadingMask: true)
            HStack(spacing: 16) {
                if hasTrack {
                    SpotifyArtworkView(artwork: controller.artwork, size: 80, cornerRadius: 12)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 12, y: 4)
                } else {
                    ZStack {
                        Circle().fill(XCastSurface.control(for: colorScheme)).frame(width: 56, height: 56)
                        Image(systemName: "music.note").font(.system(size: 22, weight: .medium)).foregroundStyle(.primary)
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    if let snapshot, hasTrack {
                        HStack(spacing: 7) {
                            if snapshot.isPlaying { XCastStatusDot(color: XCastStatus.nominal, size: 6.5) }
                            Text(snapshot.trackName).font(.system(size: 16, weight: .semibold)).tracking(-0.25)
                                .foregroundStyle(.primary).lineLimit(1)
                        }
                        Text(snapshot.subtitle).font(.system(size: 13))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1).padding(.top, 2)
                        if snapshot.duration > 0 {
                            PlaybackScrubberView(snapshot: snapshot, clock: controller.clock, thumbSize: 10,
                                                 idleFillOpacity: 0.85, activeFillOpacity: 1.0, timeFontSize: 10.5, spacing: 2) {
                                controller.seek(to: $0)
                            }
                            .padding(.top, 10)
                        }
                    } else {
                        Text("Now Playing").font(.system(size: 16, weight: .semibold)).tracking(-0.25).foregroundStyle(.primary).lineLimit(1)
                        Text("Start playback in Spotify to control it here").font(.system(size: 13))
                            .foregroundStyle(XCastSurface.secondaryInk(for: colorScheme)).lineLimit(1).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let snapshot, hasTrack {
                    MediaTransportControls(controller: controller, isPlaying: snapshot.isPlaying, spacing: 8,
                                           sideSize: 34, sideIconSize: 13, primarySize: 44, primaryIconSize: 16)
                } else {
                    Button { controller.openSpotify() } label: {
                        Text("Open Spotify").font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(XCastSurface.invertedInk(for: colorScheme))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(XCastSurface.invertedFill(for: colorScheme)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.06), radius: colorScheme == .dark ? 12 : 10, y: colorScheme == .dark ? 4 : 3)
        .overlay(RoundedRectangle(cornerRadius: XCastMetrics.cardRadius, style: .continuous)
            .strokeBorder(isSelected ? XCastSurface.subtleBorder(for: colorScheme) : XCastSurface.hairline(for: colorScheme),
                          lineWidth: isSelected ? 0.75 : 0.5))
        .padding(.vertical, 4)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }
}
