import AppKit
import SwiftUI
import XCastKit

struct MediaWorkspaceView: View {
    @ObservedObject var controller: SpotifyController
    @State private var scrubFraction: Double?
    @State private var volumeFraction: Double?

    var body: some View {
        Group {
            if let snapshot = controller.snapshot, snapshot.hasTrack {
                activeContent(snapshot)
            } else {
                emptyContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            controller.refreshNow()
            controller.beginLiveDisplay()
        }
        .onDisappear {
            controller.endLiveDisplay()
        }
    }

    private func activeContent(_ snapshot: SpotifySnapshot) -> some View {
        let progress = scrubFraction ?? snapshot.progress(at: controller.now)
        let elapsed = snapshot.duration * progress
        let remaining = max(0, snapshot.duration - elapsed)
        let volume = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let volumePercent = Int((volume * 100).rounded())

        return HStack(spacing: 28) {
            ZStack {
                if let image = controller.artwork.currentImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 240, height: 240)
                        .blur(radius: 36)
                        .opacity(0.28)
                }
                SpotifyArtworkView(artwork: controller.artwork, size: 236, cornerRadius: 16)
                    .shadow(color: .black.opacity(0.30), radius: 20, y: 10)
            }
            .frame(width: 244, height: 244)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.trackName)
                        .font(.system(size: 22, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if !snapshot.artist.isEmpty {
                        Text(snapshot.artist)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if !snapshot.album.isEmpty {
                        Text(snapshot.album)
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                VStack(spacing: 6) {
                    PlayerSlider(
                        fraction: progress,
                        idleHeight: 4,
                        activeHeight: 6,
                        thumbSize: 11,
                        idleFillOpacity: 0.72,
                        activeFillOpacity: 0.95,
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
                .padding(.top, 22)

                HStack(spacing: 0) {
                    HStack(spacing: 4) {
                        PlayerToggleButton(
                            symbol: "shuffle",
                            isActive: snapshot.isShuffling,
                            help: snapshot.isShuffling ? "Disable Shuffle (S)" : "Enable Shuffle (S)"
                        ) {
                            _ = controller.toggleShuffle()
                        }
                        PlayerToggleButton(
                            symbol: "repeat",
                            isActive: snapshot.isRepeating,
                            help: snapshot.isRepeating ? "Disable Repeat (R)" : "Enable Repeat (R)"
                        ) {
                            _ = controller.toggleRepeat()
                        }
                    }

                    Spacer()

                    HStack(spacing: 14) {
                        MediaTransportButton(symbol: "backward.fill", help: "Previous Track (⌘←)", size: 34, iconSize: 14) {
                            controller.previousTrack()
                        }
                        MediaTransportButton(
                            symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                            help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)",
                            size: 46,
                            iconSize: 17,
                            prominent: true
                        ) {
                            controller.playPause()
                        }
                        MediaTransportButton(symbol: "forward.fill", help: "Next Track (⌘→)", size: 34, iconSize: 14) {
                            controller.nextTrack()
                        }
                    }

                    Spacer()

                    Button {
                        controller.openSpotify()
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .xcastCard(radius: 8)
                    }
                    .buttonStyle(.plain)
                    .help("Open in Spotify")
                }
                .padding(.top, 18)

                HStack(spacing: 10) {
                    Button {
                        _ = controller.toggleMute()
                    } label: {
                        Image(systemName: volumeSymbol(for: volumePercent))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(volumePercent == 0 ? .tertiary : .secondary)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help("Mute / Unmute (M)")

                    PlayerSlider(
                        fraction: volume,
                        idleHeight: 3.5,
                        activeHeight: 5,
                        thumbSize: 9,
                        idleFillOpacity: 0.55,
                        activeFillOpacity: 0.85,
                        onChange: { next in
                            volumeFraction = next
                            controller.setVolume(Int((next * 100).rounded()))
                        },
                        onEnd: { next in
                            volumeFraction = nil
                            controller.setVolume(Int((next * 100).rounded()))
                        }
                    )

                    Text("\(volumePercent)%")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .xcastCard(radius: 9)
                .padding(.top, 18)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 20)
    }

    private var emptyContent: some View {
        VStack(spacing: 16) {
            SpotifyArtworkView(artwork: controller.artwork, size: 88, cornerRadius: 18)
            VStack(spacing: 4) {
                Text("Nothing Playing")
                    .font(.system(size: 16, weight: .semibold))
                Text("Start a track in Spotify to control playback here.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            Button {
                controller.openSpotify()
            } label: {
                Text("Open Spotify")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(XCastAccent.media))
            }
            .buttonStyle(.plain)
        }
    }

    private func volumeSymbol(for percent: Int) -> String {
        if percent == 0 { return "speaker.slash.fill" }
        if percent < 35 { return "speaker.wave.1.fill" }
        if percent < 70 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
