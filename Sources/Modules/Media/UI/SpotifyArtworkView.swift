import AppKit
import SwiftUI
import XCastKit

let spotifyGreen = XCastStatus.nominal

struct SpotifyArtworkView: View {
    @ObservedObject var artwork: ArtworkCache
    let size: CGFloat
    var cornerRadius: CGFloat = 10

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.primary.opacity(0.08))
            if let image = artwork.currentImage {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.34, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
    }
}

struct ArtworkBackdropView: View {
    @ObservedObject var artwork: ArtworkCache
    let blurRadius: CGFloat
    let opacity: Double
    var size: CGFloat? = nil
    var scale: CGFloat = 1.0
    var leadingMask: Bool = false

    var body: some View {
        if let image = artwork.currentImage {
            let base = Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size).blur(radius: blurRadius).scaleEffect(scale)
                .opacity(opacity).allowsHitTesting(false)
            if leadingMask {
                base.mask(LinearGradient(
                    stops: [.init(color: .white, location: 0), .init(color: .white.opacity(0.35), location: 0.35), .init(color: .clear, location: 0.72)],
                    startPoint: .leading, endPoint: .trailing
                ))
            } else {
                base
            }
        }
    }
}

struct MediaTransportControls: View {
    let controller: SpotifyController
    let isPlaying: Bool
    let spacing, sideSize, sideIconSize, primarySize, primaryIconSize: CGFloat
    var includeShortcutHints: Bool = false

    var body: some View {
        HStack(spacing: spacing) {
            MediaTransportButton(symbol: "backward.fill", help: includeShortcutHints ? "Previous Track (⌘←)" : "Previous Track",
                                 size: sideSize, iconSize: sideIconSize) { controller.previousTrack() }
            MediaTransportButton(symbol: isPlaying ? "pause.fill" : "play.fill",
                                 help: (isPlaying ? "Pause" : "Play") + (includeShortcutHints ? " (Space)" : ""),
                                 size: primarySize, iconSize: primaryIconSize, prominent: true) { controller.playPause() }
            MediaTransportButton(symbol: "forward.fill", help: includeShortcutHints ? "Next Track (⌘→)" : "Next Track",
                                 size: sideSize, iconSize: sideIconSize) { controller.nextTrack() }
        }
    }
}

struct PlaybackScrubberView: View {
    let snapshot: SpotifySnapshot
    @ObservedObject var clock: PlaybackClock
    let thumbSize: CGFloat
    let idleFillOpacity, activeFillOpacity: Double
    let timeFontSize, spacing: CGFloat
    let onSeek: (Double) -> Void

    @State private var scrubFraction: Double?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let progress = scrubFraction ?? snapshot.progress(at: clock.now)
        let elapsed = snapshot.duration * progress
        let remaining = max(0, snapshot.duration - elapsed)
        VStack(spacing: spacing) {
            PlayerSlider(fraction: progress, idleHeight: 4, activeHeight: 6, thumbSize: thumbSize,
                         idleFillOpacity: idleFillOpacity, activeFillOpacity: activeFillOpacity,
                         onChange: { scrubFraction = $0 },
                         onEnd: { scrubFraction = nil; onSeek(snapshot.duration * $0) })
            HStack {
                Text(SpotifySnapshot.formatTime(elapsed))
                Spacer()
                Text("-\(SpotifySnapshot.formatTime(remaining))")
            }
            .font(.system(size: timeFontSize, weight: .medium)).monospacedDigit()
            .foregroundStyle(XCastSurface.mutedInk(for: colorScheme))
        }
    }
}

struct MediaTransportButton: View {
    let symbol: String
    var help = ""
    var size: CGFloat = 32
    var iconSize: CGFloat = 13
    var prominent = false
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(prominent
                              ? XCastSurface.invertedFill(for: colorScheme).opacity(isHovered ? 1.0 : 0.94)
                              : (isHovered ? XCastSurface.control(for: colorScheme) : .clear))
                Image(systemName: symbol).font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(prominent ? XCastSurface.invertedInk(for: colorScheme) : .primary)
            }
            .frame(width: size, height: size).contentShape(Circle())
            .scaleEffect(isHovered ? 1.06 : 1.0).animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain).help(help).onHover { isHovered = $0 }
    }
}

struct PlayerSlider: View {
    let fraction: Double
    let idleHeight, activeHeight, thumbSize: CGFloat
    let idleFillOpacity, activeFillOpacity: Double
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    private var isActive: Bool { isDragging || isHovered }

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(fraction, 0), 1)
            let trackHeight = isActive ? activeHeight : idleHeight
            let fillWidth = max(0, min(geo.size.width, geo.size.width * clamped))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.11)).frame(height: trackHeight)
                Capsule().fill(Color.primary.opacity(isActive ? activeFillOpacity : idleFillOpacity))
                    .frame(width: fillWidth, height: trackHeight)
                Circle().fill(Color.primary).frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .offset(x: min(max(fillWidth - thumbSize / 2, 0), max(0, geo.size.width - thumbSize)))
                    .scaleEffect(isActive ? 1.0 : 0.01).opacity(isActive ? 1.0 : 0.0)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard geo.size.width > 0 else { return }
                    isDragging = true
                    onChange(min(max(v.location.x / geo.size.width, 0), 1))
                }
                .onEnded { v in
                    guard geo.size.width > 0 else { return }
                    isDragging = false
                    onEnd(min(max(v.location.x / geo.size.width, 0), 1))
                })
        }
        .frame(height: 14).onHover { isHovered = $0 }.animation(.easeOut(duration: 0.14), value: isActive)
    }
}

struct PlayerIconButton: View {
    let symbol, help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(isHovered ? .primary : .secondary).frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(isHovered ? 0.09 : 0)))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain).help(help).onHover { isHovered = $0 }
    }
}

struct PlayerToggleButton: View {
    let symbol: String
    let isActive: Bool
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isActive ? spotifyGreen : (isHovered ? .primary : .secondary))
                Circle().fill(spotifyGreen).frame(width: 3.5, height: 3.5).opacity(isActive ? 1 : 0)
            }
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(isHovered ? 0.08 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain).help(help).onHover { isHovered = $0 }
    }
}
