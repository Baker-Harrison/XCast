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
                .fill(
                    LinearGradient(
                        colors: [spotifyGreen.opacity(0.32), spotifyGreen.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let image = artwork.currentImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity.animation(.easeOut(duration: 0.18)))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(spotifyGreen)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        )
    }
}

struct MediaTransportButton: View {
    let symbol: String
    var help: String = ""
    var size: CGFloat = 30
    var iconSize: CGFloat = 13
    var prominent: Bool = false
    var active: Bool = false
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
            .scaleEffect(isHovered ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }

    private var backgroundColor: Color {
        if prominent {
            return isHovered ? spotifyGreen.opacity(0.92) : spotifyGreen
        }
        if active {
            return spotifyGreen.opacity(isHovered ? 0.28 : 0.2)
        }
        return isHovered ? Color.primary.opacity(0.12) : Color.primary.opacity(0.05)
    }

    private var foregroundColor: Color {
        if prominent { return .black }
        if active { return spotifyGreen }
        return .primary
    }
}
