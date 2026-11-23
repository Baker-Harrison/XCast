import AppKit
import SwiftUI

struct SpotifyPlayerView: View {
    @ObservedObject var controller: SpotifyController
    let onPopOut: () -> Void

    @State private var scrubFraction: Double?
    @State private var dragVolume: Double?

    var body: some View {
        ZStack {
            ambientBackdrop
            if let snapshot = controller.snapshot, snapshot.hasTrack {
                activePlayer(snapshot)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var ambientBackdrop: some View {
        if let image = controller.artwork.currentImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .blur(radius: 56)
                .opacity(0.18)
                .clipped()
                .allowsHitTesting(false)
        }
    }

    private func activePlayer(_ snapshot: SpotifySnapshot) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 22) {
                SpotifyArtworkView(artwork: controller.artwork, size: 174, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.35), radius: 20, y: 10)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(snapshot.isPlaying ? spotifyGreen : Color.secondary.opacity(0.5))
                            .frame(width: 7, height: 7)
                        Text(snapshot.isPlaying ? "PLAYING ON SPOTIFY" : "PAUSED")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                    }
                    Text(snapshot.trackName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if !snapshot.artist.isEmpty {
                        Text(snapshot.artist)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if !snapshot.album.isEmpty {
                        Text(snapshot.album)
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 8) {
                        actionPill(title: "Mini Player", symbol: "pip.enter", action: onPopOut)
                        actionPill(title: "Spotify", symbol: "arrow.up.forward.app") {
                            controller.openSpotify()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 174)
            }

            scrubber(snapshot)

            HStack(spacing: 14) {
                MediaTransportButton(
                    symbol: "shuffle",
                    help: snapshot.isShuffling ? "Disable Shuffle (S)" : "Enable Shuffle (S)",
                    size: 32,
                    iconSize: 12.5,
                    active: snapshot.isShuffling
                ) {
                    _ = controller.toggleShuffle()
                }
                MediaTransportButton(symbol: "backward.fill", help: "Previous Track (⌘←)", size: 36, iconSize: 14) {
                    controller.previousTrack()
                }
                MediaTransportButton(
                    symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                    help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)",
                    size: 48,
                    iconSize: 19,
                    prominent: true
                ) {
                    controller.playPause()
                }
                MediaTransportButton(symbol: "forward.fill", help: "Next Track (⌘→)", size: 36, iconSize: 14) {
                    controller.nextTrack()
                }
                MediaTransportButton(
                    symbol: "repeat",
                    help: snapshot.isRepeating ? "Disable Repeat (R)" : "Enable Repeat (R)",
                    size: 32,
                    iconSize: 12.5,
                    active: snapshot.isRepeating
                ) {
                    _ = controller.toggleRepeat()
                }
            }

            volumeBar(snapshot)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
    }

    private func scrubber(_ snapshot: SpotifySnapshot) -> some View {
        let liveFraction = snapshot.progress(at: controller.now)
        let displayedFraction = scrubFraction ?? liveFraction
        let displayedElapsed = snapshot.duration * displayedFraction

        return VStack(spacing: 5) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(height: 5)
                    Capsule()
                        .fill(spotifyGreen)
                        .frame(width: max(0, geo.size.width * displayedFraction), height: 5)
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                        .frame(width: scrubFraction != nil ? 13 : 10, height: scrubFraction != nil ? 13 : 10)
                        .offset(x: max(0, min(geo.size.width - 10, geo.size.width * displayedFraction - 5)))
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
                            let fraction = min(max(value.location.x / geo.size.width, 0), 1)
                            scrubFraction = nil
                            controller.seek(to: snapshot.duration * fraction)
                        }
                )
            }
            .frame(height: 16)

            HStack {
                Text(SpotifySnapshot.formatTime(displayedElapsed))
                Spacer()
                Text(SpotifySnapshot.formatTime(snapshot.duration))
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private func volumeBar(_ snapshot: SpotifySnapshot) -> some View {
        let currentVolume = Int((dragVolume ?? Double(snapshot.volume)).rounded())
        let speakerSymbol = currentVolume == 0 ? "speaker.slash.fill" : (currentVolume < 50 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
        return HStack(spacing: 10) {
            Button {
                _ = controller.toggleMute()
            } label: {
                Image(systemName: speakerSymbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
            }
            .buttonStyle(.plain)
            .help("Mute / Unmute (M)")

            Slider(
                value: Binding(
                    get: { dragVolume ?? Double(snapshot.volume) },
                    set: { newValue in
                        dragVolume = newValue
                        controller.setVolume(Int(newValue.rounded()))
                    }
                ),
                in: 0...100,
                onEditingChanged: { editing in
                    if !editing { dragVolume = nil }
                }
            )
            .tint(spotifyGreen)
            .controlSize(.small)

            Text("\(currentVolume)%")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 4)
    }

    private func actionPill(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(Color.primary.opacity(0.08))
            )
            .overlay(
                Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            SpotifyArtworkView(artwork: controller.artwork, size: 88, cornerRadius: 18)
            Text("Nothing Playing on Spotify")
                .font(.system(size: 16, weight: .semibold))
            Text("Start a song in Spotify and it will appear here with album art and live playback controls.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            HStack(spacing: 10) {
                Button {
                    controller.openSpotify()
                } label: {
                    Label("Open Spotify", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(spotifyGreen))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)

                Button {
                    controller.playPause()
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.primary.opacity(0.09)))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
    }
}
