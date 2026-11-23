import AppKit
import SwiftUI
import XCastKit

@MainActor
final class SpotifyMiniPlayer {
    private static let size = NSSize(width: 332, height: 78)

    private let controller: SpotifyController
    private let onExpand: () -> Void
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible == true }

    init(controller: SpotifyController, onExpand: @escaping () -> Void) {
        self.controller = controller
        self.onExpand = onExpand
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        if let panel {
            panel.orderFront(nil)
            return
        }
        let frame = defaultFrame()
        let chrome = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        chrome.material = .hudWindow
        chrome.blendingMode = .behindWindow
        chrome.state = .active
        chrome.wantsLayer = true
        chrome.layer?.cornerRadius = 15
        chrome.layer?.cornerCurve = .continuous
        chrome.layer?.masksToBounds = true
        chrome.layer?.borderWidth = 1
        chrome.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let root = MiniPlayerContentView(
            controller: controller,
            onExpand: { [weak self] in
                self?.hide()
                self?.onExpand()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        )
        let hosting = NSHostingView(rootView: root)
        hosting.frame = chrome.bounds
        hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting)

        let floating = NSPanel.floating(
            frame: frame,
            content: chrome,
            level: .floating,
            collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary],
            hasShadow: true,
            movableByBackground: true
        )
        floating.isReleasedWhenClosed = false
        floating.orderFront(nil)
        panel = floating
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    private func defaultFrame() -> NSRect {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(
            x: visible.maxX - Self.size.width - 20,
            y: visible.minY + 20
        )
        return NSRect(origin: origin, size: Self.size)
    }
}

private struct MiniPlayerContentView: View {
    @ObservedObject var controller: SpotifyController
    let onExpand: () -> Void
    let onClose: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                SpotifyArtworkView(artwork: controller.artwork, size: 50, cornerRadius: 8)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                    .onTapGesture(perform: onExpand)

                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.snapshot?.trackName ?? "Spotify")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(controller.snapshot?.artist.isEmpty == false ? (controller.snapshot?.artist ?? "") : "Not playing")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: onExpand)

                HStack(spacing: 4) {
                    MediaTransportButton(symbol: "backward.fill", help: "Previous Track", size: 26, iconSize: 10.5) {
                        controller.previousTrack()
                    }
                    MediaTransportButton(
                        symbol: controller.snapshot?.isPlaying == true ? "pause.fill" : "play.fill",
                        help: controller.snapshot?.isPlaying == true ? "Pause" : "Play",
                        size: 32,
                        iconSize: 12.5,
                        prominent: true
                    ) {
                        controller.playPause()
                    }
                    MediaTransportButton(symbol: "forward.fill", help: "Next Track", size: 26, iconSize: 10.5) {
                        controller.nextTrack()
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)

            progressLine
        }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                HStack(spacing: 4) {
                    miniCornerButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Open in Launcher", action: onExpand)
                    miniCornerButton(symbol: "xmark", help: "Close Mini Player", action: onClose)
                }
                .padding(6)
                .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .onAppear { controller.beginLiveDisplay() }
        .onDisappear { controller.endLiveDisplay() }
    }

    @ViewBuilder
    private var progressLine: some View {
        let fraction = controller.snapshot?.progress(at: controller.now) ?? 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.08))
                Rectangle()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: 3)
    }

    private func miniCornerButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(.regularMaterial))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
