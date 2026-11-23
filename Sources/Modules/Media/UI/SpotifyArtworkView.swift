import AppKit
import SwiftUI

let spotifyGreen = Color(red: 0.11, green: 0.73, blue: 0.33)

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
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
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
                return isHovered ? Color.white : Color.white.opacity(0.92)
            }
            return isHovered ? Color.primary : Color.primary.opacity(0.88)
        }
        if active {
            return (onDarkSurface ? Color.white : Color.primary).opacity(isHovered ? 0.24 : 0.16)
        }
        return (onDarkSurface ? Color.white : Color.primary).opacity(isHovered ? 0.14 : 0.0)
    }

    private var foregroundColor: Color {
        if prominent {
            return onDarkSurface ? .black : Color(nsColor: .windowBackgroundColor)
        }
        if active {
            return onDarkSurface ? .white : .primary
        }
        return onDarkSurface ? Color.white.opacity(0.86) : Color.primary.opacity(0.82)
    }
}
