import AppKit
import SwiftUI

struct SpotifyPlayerView: View {
    @ObservedObject var controller: SpotifyController
    let onPopOut: () -> Void

    @State private var scrubFraction: Double?
    @State private var isScrubberHovered = false
    @State private var volumeFraction: Double?
    @State private var isVolumeHovered = false
    @State private var isCanvasHovered = false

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
        .onHover { isCanvasHovered = $0 }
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
                    .scaleEffect(1.4)
                    .blur(radius: 72)
                    .saturation(1.2)
                LinearGradient(
                    colors: [Color.black.opacity(0.42), Color.black.opacity(0.72)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .allowsHitTesting(false)
        } else {
            LinearGradient(
                colors: [Color.black.opacity(0.24), Color.black.opacity(0.46)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func activePlayer(_ snapshot: SpotifySnapshot) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 26)

            SpotifyArtworkView(artwork: controller.artwork, size: 212, cornerRadius: 16)
                .shadow(color: .black.opacity(0.46), radius: 28, y: 14)
                .scaleEffect(snapshot.isPlaying ? 1.0 : 0.94)
                .animation(.spring(response: 0.34, dampingFraction: 0.8), value: snapshot.isPlaying)

            Spacer(minLength: 22)

            VStack(spacing: 4) {
                Text(snapshot.trackName)
                    .font(.system(size: 17.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !snapshot.artist.isEmpty {
                    Text(snapshot.artist)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 36)

            Spacer(minLength: 20)

            scrubber(snapshot)
                .padding(.horizontal, 36)

            Spacer(minLength: 14)

            HStack(spacing: 38) {
                glyphButton(symbol: "backward.fill", size: 20, help: "Previous Track (⌘←)") {
                    controller.previousTrack()
                }
                glyphButton(
                    symbol: snapshot.isPlaying ? "pause.fill" : "play.fill",
                    size: 30,
                    help: snapshot.isPlaying ? "Pause (Space)" : "Play (Space)"
                ) {
                    controller.playPause()
                }
                glyphButton(symbol: "forward.fill", size: 20, help: "Next Track (⌘→)") {
                    controller.nextTrack()
                }
            }

            Spacer(minLength: 20)

            volumeBar(snapshot)
                .padding(.horizontal, 56)

            Spacer(minLength: 22)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                cornerAction(symbol: "pip.enter", help: "Mini Player (P)", action: onPopOut)
                cornerAction(symbol: "arrow.up.forward.app", help: "Open in Spotify (O)") {
                    controller.openSpotify()
                }
            }
            .padding(.top, 14)
            .padding(.trailing, 14)
            .opacity(isCanvasHovered ? 0.9 : 0.35)
            .animation(.easeOut(duration: 0.16), value: isCanvasHovered)
        }
    }

    private func scrubber(_ snapshot: SpotifySnapshot) -> some View {
        let liveFraction = snapshot.progress(at: controller.now)
        let fraction = scrubFraction ?? liveFraction
        let elapsed = snapshot.duration * fraction
        let remaining = max(0, snapshot.duration - elapsed)
        let active = scrubFraction != nil || isScrubberHovered

        return VStack(spacing: 5) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: active ? 5 : 3.5)
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.95 : 0.78))
                        .frame(width: max(0, geo.size.width * fraction), height: active ? 5 : 3.5)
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
            .frame(height: 12)
            .onHover { isScrubberHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: active)

            HStack {
                Text(SpotifySnapshot.formatTime(elapsed))
                Spacer()
                Text("-\(SpotifySnapshot.formatTime(remaining))")
            }
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Color.white.opacity(0.46))
        }
    }

    private func volumeBar(_ snapshot: SpotifySnapshot) -> some View {
        let fraction = volumeFraction ?? (Double(snapshot.volume) / 100.0)
        let active = volumeFraction != nil || isVolumeHovered

        return HStack(spacing: 9) {
            Button {
                _ = controller.toggleMute()
            } label: {
                Image(systemName: snapshot.volume == 0 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(width: 14)
            }
            .buttonStyle(.plain)
            .help("Mute / Unmute (M)")

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.15))
                        .frame(height: active ? 4.5 : 3)
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.85 : 0.52))
                        .frame(width: max(0, geo.size.width * fraction), height: active ? 4.5 : 3)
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
            .frame(height: 12)
            .onHover { isVolumeHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: active)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(width: 14)
        }
    }

    private func glyphButton(symbol: String, size: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        GlyphTransportButton(symbol: symbol, size: size, help: help, action: action)
    }

    private func cornerAction(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            SpotifyArtworkView(artwork: controller.artwork, size: 96, cornerRadius: 20)
                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
            VStack(spacing: 5) {
                Text("Nothing Playing")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Start a song in Spotify to control playback here.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.6))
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
                    .background(Capsule().fill(Color.white))
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
        }
        .padding(28)
    }
}

private struct GlyphTransportButton: View {
    let symbol: String
    let size: CGFloat
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Color.white.opacity(isHovered ? 1.0 : 0.88))
                .frame(width: size + 20, height: size + 16)
                .contentShape(Rectangle())
                .scaleEffect(isHovered ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }
}
