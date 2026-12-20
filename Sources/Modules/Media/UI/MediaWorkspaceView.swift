import AppKit
import SwiftUI
import XCastKit

struct MediaWorkspaceView: View {
    @ObservedObject var controller: SpotifyController
    let settings: () -> Void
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
                .font(.system(size: 22, weight: .semibold)).tracking(-0.6).lineLimit(2)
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
                .frame(maxWidth: .infinity).padding(.top, 11)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlbumCoverBackground(artwork: controller.artwork) }
        .overlay(alignment: .topTrailing) {
            Button(action: settings) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 32, height: 32)
                    .background(.black.opacity(0.46), in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("Media Settings").padding(18)
        }
        .environment(\.colorScheme, .dark)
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
}

private struct AlbumCoverBackground: View {
    @ObservedObject var artwork: ArtworkCache

    var body: some View {
        Color(white: 0.063)
            .overlay {
                if let image = artwork.currentImage {
                    GeometryReader { bounds in
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                            .frame(width: bounds.size.width, height: bounds.size.height, alignment: .bottom)
                            .offset(y: -bounds.size.height * 0.34)
                            .id(ObjectIdentifier(image)).transition(.opacity)
                    }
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
                    .init(color: .black.opacity(0.67), location: 0.56),
                    .init(color: Color(white: 0.063), location: 0.66),
                    .init(color: Color(white: 0.055), location: 0.95)
                ], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }
}
