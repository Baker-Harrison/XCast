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
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.08))
            if let image = artwork.currentImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.34, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
    }
}

struct MediaTransportButton: View {
    let symbol: String
    var help: String = ""
    var size: CGFloat = 32
    var iconSize: CGFloat = 13
    var prominent: Bool = false
    var active: Bool = false
    var onDarkSurface: Bool = false
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(backgroundColor)
                Image(systemName: symbol)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(foregroundColor)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .scaleEffect(isHovered ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }

    private var backgroundColor: Color {
        if prominent {
            if onDarkSurface {
                return isHovered ? Color.white : Color.white.opacity(0.94)
            }
            return XCastSurface.invertedFill(for: colorScheme).opacity(isHovered ? 1.0 : 0.94)
        }
        if active {
            return (onDarkSurface ? Color.white : Color.primary).opacity(isHovered ? 0.24 : 0.16)
        }
        if onDarkSurface {
            return Color.white.opacity(isHovered ? 0.16 : 0.0)
        }
        return isHovered ? XCastSurface.control(for: colorScheme) : Color.clear
    }

    private var foregroundColor: Color {
        if prominent {
            return onDarkSurface ? .black : XCastSurface.invertedInk(for: colorScheme)
        }
        if active {
            return onDarkSurface ? .white : .primary
        }
        return onDarkSurface ? Color.white.opacity(0.90) : Color.primary
    }
}

struct PlayerSlider: View {
    let fraction: Double
    let idleHeight: CGFloat
    let activeHeight: CGFloat
    let thumbSize: CGFloat
    let idleFillOpacity: Double
    let activeFillOpacity: Double
    var onDarkSurface: Bool = false
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    private var isActive: Bool { isDragging || isHovered }
    private var ink: Color { onDarkSurface ? .white : .primary }

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(fraction, 0), 1)
            let trackHeight = isActive ? activeHeight : idleHeight
            let fillWidth = max(0, min(geo.size.width, geo.size.width * clamped))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ink.opacity(onDarkSurface ? 0.24 : 0.11))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(ink.opacity(isActive ? activeFillOpacity : idleFillOpacity))
                    .frame(width: fillWidth, height: trackHeight)
                Circle()
                    .fill(ink)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .offset(x: min(max(fillWidth - thumbSize / 2, 0), max(0, geo.size.width - thumbSize)))
                    .scaleEffect(isActive ? 1.0 : 0.01)
                    .opacity(isActive ? 1.0 : 0.0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard geo.size.width > 0 else { return }
                        isDragging = true
                        onChange(min(max(value.location.x / geo.size.width, 0), 1))
                    }
                    .onEnded { value in
                        guard geo.size.width > 0 else { return }
                        isDragging = false
                        onEnd(min(max(value.location.x / geo.size.width, 0), 1))
                    }
            )
        }
        .frame(height: 14)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isActive)
    }
}

struct PlayerIconButton: View {
    let symbol: String
    let help: String
    var onDarkSurface: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let fg: Color = onDarkSurface
            ? Color.white.opacity(isHovered ? 1.0 : 0.78)
            : (isHovered ? .primary : .secondary)
        let bg: Color = (onDarkSurface ? Color.white : Color.primary).opacity(isHovered ? (onDarkSurface ? 0.16 : 0.09) : 0.0)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(fg)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(bg)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }
}

struct PlayerToggleButton: View {
    let symbol: String
    let isActive: Bool
    let help: String
    var onDarkSurface: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let inactiveColor: Color = onDarkSurface
            ? Color.white.opacity(isHovered ? 1.0 : 0.72)
            : (isHovered ? .primary : .secondary)
        let bg: Color = (onDarkSurface ? Color.white : Color.primary).opacity(isHovered ? (onDarkSurface ? 0.15 : 0.08) : 0.0)
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isActive ? spotifyGreen : inactiveColor)
                Circle()
                    .fill(spotifyGreen)
                    .frame(width: 3.5, height: 3.5)
                    .opacity(isActive ? 1.0 : 0.0)
            }
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(bg)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }
}
