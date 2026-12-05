import AppKit
import SwiftUI
import XCastKit

@MainActor
final class SpotifyMiniPlayer {
    private static let size = NSSize(width: 332, height: 78)
    private let controller: SpotifyController
    private let onExpand: () -> Void
    private var panel: NSPanel?

    init(controller: SpotifyController, onExpand: @escaping () -> Void) {
        self.controller = controller
        self.onExpand = onExpand
    }

    func show() {
        if let panel { panel.orderFront(nil); return }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = NSRect(origin: NSPoint(x: visible.maxX - Self.size.width - 20, y: visible.minY + 20), size: Self.size)
        let chrome = XCastSurfaceView(frame: NSRect(origin: .zero, size: frame.size), cornerRadius: 18)
        let root = MiniPlayerContentView(controller: controller,
                                         onExpand: { [weak self] in self?.hide(); self?.onExpand() },
                                         onClose: { [weak self] in self?.hide() })
        let hosting = NSHostingView(rootView: root)
        hosting.frame = chrome.bounds
        hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting)

        let floating = NSPanel.floating(frame: frame, content: chrome, level: .floating,
                                        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary],
                                        hasShadow: true, movableByBackground: true)
        floating.isReleasedWhenClosed = false
        floating.orderFront(nil)
        panel = floating
        controller.beginLiveDisplay()
    }

    func hide() {
        guard let panel else { return }
        panel.orderOut(nil); panel.contentView = nil; self.panel = nil
        controller.endLiveDisplay()
    }
}

private struct MiniPlayerContentView: View {
    @ObservedObject var controller: SpotifyController
    let onExpand, onClose: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                SpotifyArtworkView(artwork: controller.artwork, size: 50, cornerRadius: 8)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2).onTapGesture(perform: onExpand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.snapshot?.trackName ?? "Spotify").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(controller.snapshot?.artist.isEmpty == false ? (controller.snapshot?.artist ?? "") : "Not playing")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(perform: onExpand)
                MediaTransportControls(controller: controller, isPlaying: controller.snapshot?.isPlaying == true,
                                       spacing: 4, sideSize: 26, sideIconSize: 10.5, primarySize: 32, primaryIconSize: 12.5)
            }
            .padding(.horizontal, 12).frame(maxHeight: .infinity)
            MiniProgressLine(snapshot: controller.snapshot, clock: controller.clock)
        }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                HStack(spacing: 4) {
                    miniCornerButton("arrow.up.left.and.arrow.down.right", "Open in Launcher", onExpand)
                    miniCornerButton("xmark", "Close Mini Player", onClose)
                }
                .padding(6).transition(.opacity)
            }
        }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
    }

    private func miniCornerButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 18, height: 18).background(Circle().fill(.regularMaterial))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
        .buttonStyle(.plain).help(help)
    }
}

private struct MiniProgressLine: View {
    let snapshot: SpotifySnapshot?
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        let fraction = snapshot?.progress(at: clock.now) ?? 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.08))
                Rectangle().fill(Color.primary.opacity(0.45)).frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: 3)
    }
}
